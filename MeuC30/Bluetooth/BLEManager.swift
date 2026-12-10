import Combine
import CoreBluetooth
import Foundation
import UIKit
import WidgetKit

enum ConnectionState: Equatable {
    case idle
    case scanning
    case connecting(String)
    case discovering
    case configuringNotifications
    case ready(String)
    case failed(String)

    var label: String {
        switch self {
        case .idle: return "Desconectado"
        case .scanning: return "Procurando…"
        case .connecting(let name): return "Conectando em \(name)…"
        case .discovering: return "Conectado — descobrindo serviços…"
        case .configuringNotifications: return "Configurando notificações…"
        case .ready(let name): return "Pronto — \(name)"
        case .failed(let reason): return "Falha: \(reason)"
        }
    }
}

/// Gerencia BLE e o estado OBSERVADO do fone. v0.2.8: bateria
/// automática (v0.2.7), modo ANC (0311) e EQ (0E02) validados no
/// hardware, e controles liberados por autorização do usuário com
/// SET documentado + releitura: desativar toque (0313), volume
/// dos avisos (0320) e cenas ANC (0325). Dois aparelhos removido
/// na v0.3.2 a pedido do usuário.
/// Um envio por toque, sem reenvio automático. Encontrar fones,
/// modo filme e modo jogo foram removidos a pedido do usuário.
/// ANC adaptativo segue somente leitura (SET não confirmado para
/// este aparelho, não inferido); gestos não liberados.
final class BLEManager: NSObject, ObservableObject {
    @Published var bluetoothState: CBManagerState = .unknown
    @Published var connectionState: ConnectionState = .idle
    @Published var devices: [DiscoveredDevice] = []
    /// Aparelhos cujo advertisement já foi registrado nesta varredura
    /// (só deduplicação em memória; identificador não é exibido).
    private var loggedAdvertisementIDs: Set<UUID> = []
    @Published var notifyEnabled = false
    @Published var servicesInfo: [DiscoveredServiceInfo] = []
    @Published var observed: [UInt16: ObservedValue] = [:]
    @Published var readResults: [String: ReadResult] = [:]
    @Published var isRunningDiagnostics = false
    @Published var diagnosticPhase = "Idle"
    @Published var lastUpdate: Date?
    /// Estado do envio de modo ANC (validado no hardware na v0.2.5).
    @Published var ancModeSendState: ANCModeSendState = .idle
    /// Estado do envio de EQ (validado no hardware na v0.2.6).
    @Published var eqSendState: EQSendState = .idle
    /// Estados dos controles liberados na v0.2.8 (releitura confirma).
    @Published var touchSendState: ControlSendState = .idle
    @Published var promptVolumeSendState: ControlSendState = .idle
    @Published var ancSceneSendState: ControlSendState = .idle
    /// Monitor de bateria (Features/BatteryMonitor.swift): frescor
    /// honesto por componente, sem valor velho exibido como atual.
    @Published private(set) var battery = BatteryMonitor()
    /// Firmware S22 lido NESTA conexão (resposta 8309 após conectar).
    /// Sem isso, os botões de modo ANC ficam desabilitados.
    @Published private(set) var firmwareS22ConfirmedThisSession = false

    let logger = ProtocolLogger()

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var parser = PacketParser()
    private var queue = DiagnosticQueue()
    private var scanTimer: DispatchWorkItem?
    private var connectTimer: DispatchWorkItem?
    private var writeTimer: DispatchWorkItem?
    private var replyTimer: DispatchWorkItem?
    private var batteryPollTimer: DispatchWorkItem?
    private var batteryMonitoringActive = false
    /// Fonte de cada leitura de bateria enfileirada (por specID).
    private var batteryReadSources: [String: BatterySource] = [:]
    /// Reconexão automática (v0.6.0): periférico da última conexão
    /// (UUID do iOS, nunca MAC) e respeito à desconexão manual
    /// nesta sessão do app.
    private var userDisconnectedManually = false
    private var autoReconnectPending = false
    private var autoReconnectAttemptedThisForeground = false
    private static let knownPeripheralKey = "knownPeripheralUUID.v1"
    private var knownPeripheralUUID: UUID? {
        get {
            UserDefaults.standard.string(forKey: Self.knownPeripheralKey)
                .flatMap(UUID.init(uuidString:))
        }
        set {
            UserDefaults.standard.set(newValue?.uuidString,
                                      forKey: Self.knownPeripheralKey)
        }
    }
    private var cancellables: Set<AnyCancellable> = []

    var isReady: Bool {
        if case .ready = connectionState { return notifyEnabled && writeCharacteristic != nil }
        return false
    }

    /// Botões de modo ANC só habilitam com conexão pronta (notify 1102
    /// confirmado), firmware S22 lido nesta sessão e nada em andamento.
    var controlSendInProgress: Bool {
        touchSendState.isInProgress
            || promptVolumeSendState.isInProgress || ancSceneSendState.isInProgress
    }

    var canSetANCMode: Bool {
        isReady && firmwareS22ConfirmedThisSession
            && !isRunningDiagnostics && !ancModeSendState.isInProgress
            && !eqSendState.isInProgress && !controlSendInProgress
    }

    /// Controles v0.2.8: mesmo padrão seguro do modo ANC.
    var canSendControl: Bool {
        isReady && firmwareS22ConfirmedThisSession
            && !isRunningDiagnostics && !ancModeSendState.isInProgress
            && !eqSendState.isInProgress && !controlSendInProgress
    }

    /// Aplicar EQ exige o mesmo que o modo ANC: conexão pronta (notify
    /// 1102 confirmado), firmware S22 lido nesta sessão e nada em
    /// andamento (diagnóstico, ANC e EQ se excluem mutuamente).
    var canApplyEQ: Bool {
        isReady && firmwareS22ConfirmedThisSession
            && !isRunningDiagnostics && !ancModeSendState.isInProgress
            && !eqSendState.isInProgress && !controlSendInProgress
    }

    /// Atualização manual de bateria: só com fila ociosa e nada em
    /// andamento (não compete com diagnóstico/ANC/EQ).
    var canRefreshBattery: Bool {
        isReady && queue.isIdle && !isRunningDiagnostics
            && !ancModeSendState.isInProgress && !eqSendState.isInProgress
            && !controlSendInProgress
    }

    func batteryReading(_ component: BatteryComponent) -> BatteryReading {
        battery.reading(for: component)
    }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
        // Repassa mudanças do logger para a interface atualizar o log ao vivo.
        logger.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        // Polling de bateria só em primeiro plano: para em background,
        // retoma ao voltar (se ainda conectado).
        NotificationCenter.default.publisher(
            for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                self?.batteryPollTimer?.cancel()
                self?.autoReconnectAttemptedThisForeground = false
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(
            for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                if !self.isReady {
                    self.attemptAutoReconnect()
                    return
                }
                self.battery.refresh()
                // v0.5.0: ao voltar ao primeiro plano, lê já (se a
                // fila estiver livre) em vez de esperar o próximo
                // ciclo — antes só remarcava o timer.
                self.attemptBatteryPoll()
            }
            .store(in: &cancellables)
    }

    // MARK: - Scan / conexão

    /// Varredura manual (botão) limpa a desconexão manual;
    /// varredura automática (reconexão) conecta sozinha ao
    /// periférico conhecido quando ele aparecer.
    func startScan(autoReconnect: Bool = false) {
        if !autoReconnect {
            userDisconnectedManually = false
            autoReconnectPending = false
        }
        guard central.state == .poweredOn else {
            connectionState = .failed("Bluetooth desligado ou sem permissão")
            return
        }
        devices.removeAll()
        loggedAdvertisementIDs.removeAll()
        connectionState = .scanning
        logger.log("INFO", "Varredura iniciada")
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        scanTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, case .scanning = self.connectionState else { return }
            self.stopScan()
            self.connectionState = self.devices.isEmpty
                ? .failed("nenhum candidato encontrado; abra o estojo e tente de novo")
                : .idle
        }
        scanTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + BLEConstants.scanTimeout, execute: timer)
    }

    func stopScan() {
        central.stopScan()
        scanTimer?.cancel()
        if case .scanning = connectionState { connectionState = .idle }
    }

    func connect(to device: DiscoveredDevice, manual: Bool = true) {
        if manual {
            userDisconnectedManually = false
        }
        autoReconnectPending = false
        stopScan()
        peripheral = device.peripheral
        device.peripheral.delegate = self
        connectionState = .connecting(device.name)
        logger.log("INFO", "Conectando em \(device.name) (\(device.candidateReason))")
        central.connect(device.peripheral, options: nil)
        connectTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, case .connecting = self.connectionState else { return }
            self.logger.log("ERRO", "Timeout de conexão")
            self.disconnect(manual: false)
            self.connectionState = .failed("timeout ao conectar; feche o app oficial e tente de novo")
        }
        connectTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + BLEConstants.connectTimeout, execute: timer)
    }

    /// Desconexão pelo botão é manual: a reconexão automática
    /// não insiste até reabrir o app ou tocar em conectar/procurar.
    func disconnect(manual: Bool = true) {
        if manual {
            userDisconnectedManually = true
            autoReconnectPending = false
        }
        connectTimer?.cancel()
        stopBatteryMonitoring()
        cancelPendingWork(reason: "desconexão")
        battery.endSession()
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        notifyEnabled = false
        writeCharacteristic = nil
        parser.reset()
        if case .failed = connectionState {} else { connectionState = .idle }
        logger.log("INFO", "Desconectado (logs e últimas leituras preservados)")
    }

    /// Reconectar sozinho ao abrir/voltar ao primeiro plano
    /// (v0.6.0), só com periférico conhecido de conexão anterior
    /// e sem contrariar desconexão manual. Sem comandos novos:
    /// é o mesmo caminho de conexão de sempre.
    func attemptAutoReconnect() {
        let busy: Bool = {
            switch connectionState {
            case .scanning, .connecting, .discovering,
                 .configuringNotifications, .ready:
                return true
            case .idle, .failed:
                return false
            }
        }()
        guard AutoReconnectPolicy.shouldAttempt(
            hasKnownPeripheral: knownPeripheralUUID != nil,
            userDisconnectedManually: userDisconnectedManually,
            isReady: isReady,
            isBusyConnectingOrScanning: busy,
            alreadyAttemptedThisForeground: autoReconnectAttemptedThisForeground),
            central.state == .poweredOn,
            let knownID = knownPeripheralUUID else { return }
        autoReconnectAttemptedThisForeground = true
        if let known = central.retrievePeripherals(withIdentifiers: [knownID]).first {
            logger.log("INFO", "Reconexão automática ao periférico conhecido")
            connect(to: DiscoveredDevice(
                id: known.identifier, name: known.name ?? "C30",
                candidateReason: "periférico conhecido", rssi: 0,
                peripheral: known), manual: false)
        } else {
            logger.log("INFO", "Reconexão automática: procurando o periférico conhecido")
            autoReconnectPending = true
            startScan(autoReconnect: true)
        }
    }

    private func cancelPendingWork(reason: String) {
        // Envio de modo ANC em andamento morre com a conexão: estado
        // honesto de falha, sem reenvio. Firmware confirmado vale só
        // para a sessão em que foi lido.
        if ancModeSendState.isInProgress {
            failANCModeSend(reason: reason)
        }
        if eqSendState.isInProgress {
            failEQSend(reason: reason)
        }
        failControlSendsInProgress(reason: reason)
        firmwareS22ConfirmedThisSession = false
        let affectedItems = [queue.current].compactMap { $0 } + queue.pending
        let affected = affectedItems.map(\.specID)
        for item in affectedItems { noteBatteryReadFailed(item) }
        // Todo cancelamento aqui é por desconexão: nenhum callback atrasado
        // deve ser esperado na próxima conexão.
        queue.cancelAll(disconnected: true)
        writeTimer?.cancel()
        replyTimer?.cancel()
        for specID in affected where readResults[specID] == .pending || readResults[specID] == .notRun {
            readResults[specID] = .writeError(reason)
        }
        if isRunningDiagnostics {
            diagnosticPhase = "Error: \(reason)"
        }
        isRunningDiagnostics = false
    }

    // MARK: - Leituras de diagnóstico (somente leitura)
    //
    // Fluxo por consulta: fila -> TX enviado -> escrita confirmada pelo
    // CoreBluetooth -> (só então) prazo de resposta -> resposta do fone ou
    // timeout. Escrita confirmada NÃO significa comando executado.

    func runDiagnosticReads() {
        guard isReady, !isRunningDiagnostics, !ancModeSendState.isInProgress,
              !eqSendState.isInProgress, !controlSendInProgress else { return }
        isRunningDiagnostics = true
        diagnosticPhase = "Queued"
        for spec in CommandRegistry.diagnosticGets {
            guard let get = spec.getCommand else { continue }
            readResults[spec.id] = .notRun
            queue.enqueue(DiagnosticQueue.Item(
                id: UUID(), specID: spec.id, getCommand: get,
                data: PeatsProtocol.frame(command: get)))
            logger.log("FILA", "Consulta \(spec.name) (\(String(format: "%04X", get))) colocada na fila")
        }
        logger.log("INFO", "Leituras de diagnóstico iniciadas (somente GET, nenhum comando de alteração)")
        drainQueue()
    }

    // MARK: - Modo ANC (SET validado na v0.2.5)
    //
    // Um SET por toque, nunca repetido automaticamente. O SET pode não
    // ter ACK: a confirmação é a releitura do GET 0310 (e 0324 para a
    // cena) enfileirada logo depois. Releitura com o valor alvo =
    // confirmado; outro valor, timeout ou erro = falhou, sem reenviar.

    func setANCMode(_ mode: ANCMode) {
        guard canSetANCMode else {
            logger.log("INFO", "Envio de modo ANC recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        ancModeSendState = .sending(mode)
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: "anc-mode-set", getCommand: 0x0311,
            data: mode.setFrame, expectsReply: false))
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: "anc-mode-confirm", getCommand: 0x0310,
            data: PeatsProtocol.frame(command: 0x0310)))
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: "anc-level-confirm", getCommand: 0x0324,
            data: PeatsProtocol.frame(command: 0x0324)))
        logger.log("FILA", "SET modo ANC \(mode.label) (0311) + releituras 0310/0324 colocados na fila")
        drainQueue()
    }

    private func failANCModeSend(reason: String) {
        switch ancModeSendState {
        case .sending(let mode), .awaitingConfirmation(let mode):
            ancModeSendState = .failed(mode, reason)
            logger.log("ERRO", "Modo ANC \(mode.label) não confirmado: \(reason). Sem reenvio automático.")
        case .idle, .confirmed, .failed:
            break
        }
    }

    /// Avalia a releitura 8310 após o SET. Só decide se ainda aguardava
    /// confirmação (um SET que já falhou não vira confirmado por acaso).
    private func evaluateANCModeConfirmation(payload: [UInt8]) {
        guard case .awaitingConfirmation(let target) = ancModeSendState else { return }
        if ANCMode.fromReplyPayload(payload) == target {
            ancModeSendState = .confirmed(target)
            Haptics.success()
            logger.log("INFO", "Modo ANC \(target.label) confirmado pela releitura 8310 = \(PeatsProtocol.hex(payload))")
        } else {
            failANCModeSend(reason: "releitura 8310 = \(PeatsProtocol.hex(payload)), esperado valor \(target.rawValue)")
        }
    }

    // MARK: - Aplicar EQ (liberado para teste na v0.2.6)
    //
    // 9 frames 0E02 (vendor 001D), um por banda, pela fila existente,
    // somente por toque explícito. Sem ACK/leitura de EQ conhecidos:
    // escrita confirmada só avança para a próxima banda; o estado
    // final é "enviado — sem confirmação de leitura". Se uma escrita
    // falhar, o restante é cancelado e a banda é reportada.

    func applyEQ(presetName: String, offsets: [Double]) {
        guard canApplyEQ else {
            logger.log("INFO", "Aplicar EQ recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        let clamped = EQModel.clamped(offsets)
        let preset = EQModel.preset(named: presetName)
        eqSendState = .sending(bandIndex: 0, presetName: preset.name, offsets: clamped)
        for (index, frame) in EQApply.frames(preset: preset, offsets: clamped).enumerated() {
            queue.enqueue(DiagnosticQueue.Item(
                id: UUID(), specID: "eq-band-\(index + 1)", getCommand: EQApply.command,
                data: frame, expectsReply: false))
        }
        logger.log("FILA", "Aplicar EQ: preset \(preset.name), 9 frames 0E02 (vendor 001D) colocados na fila; ajustes \(clamped.map { EQModel.formattedDB($0) }.joined(separator: ", "))")
        drainQueue()
    }

    /// Banda (0-based) de um item de EQ pelo specID "eq-band-N".
    private func eqBandIndex(for specID: String) -> Int? {
        guard specID.hasPrefix("eq-band-"),
              let n = Int(specID.dropFirst("eq-band-".count)),
              (1...EQModel.bands.count).contains(n) else { return nil }
        return n - 1
    }

    private func failEQSend(reason: String) {
        guard case .sending(let bandIndex, _, _) = eqSendState else { return }
        let label = EQModel.bands[bandIndex].label
        eqSendState = .failed(bandLabel: label, reason: reason)
        logger.log("ERRO", "EQ não enviado por completo: falhou na banda \(label) (\(reason)). Restante cancelado, sem reenvio automático.")
        // Para o restante: só há itens de EQ pendentes (exclusão mútua).
        queue.cancelAll()
    }

    // MARK: - Controles liberados na v0.2.8 (SET documentado + releitura)
    //
    // Mesmo padrão do modo ANC: um SET por toque, sem ACK esperado,
    // confirmação somente pela releitura do GET. Outro valor,
    // timeout, erro ou desconexão = falhou, sem reenviar.

    private func enqueueControl(setSpecID: String, frame: Data,
                                confirmSpecID: String, confirmGet: UInt16,
                                logLine: String) {
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: setSpecID, getCommand: confirmGet,
            data: frame, expectsReply: false))
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: confirmSpecID, getCommand: confirmGet,
            data: PeatsProtocol.frame(command: confirmGet)))
        logger.log("FILA", logLine)
        drainQueue()
    }

    func setTouchDisable(on: Bool) {
        guard canSendControl else {
            logger.log("INFO", "Envio de desativar toque recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        let label = "desativar toque \(on ? "ligado" : "desligado")"
        touchSendState = .sending(label)
        pendingControlTargets["touch-confirm"] = on ? 1 : 0
        enqueueControl(setSpecID: "touch-set",
                       frame: ScalarControl.touchDisableFrame(on: on),
                       confirmSpecID: "touch-confirm", confirmGet: 0x0312,
                       logLine: "SET desativar toque \(on ? 1 : 0) (0313) + releitura 0312 colocados na fila")
    }

    func setPromptVolume(_ value: Int) {
        guard canSendControl else {
            logger.log("INFO", "Envio de volume dos avisos recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        let clamped = ScalarControl.clampedPromptVolume(value)
        promptVolumeSendState = .sending("volume dos avisos \(clamped)")
        pendingControlTargets["prompt-volume-confirm"] = UInt8(clamped)
        enqueueControl(setSpecID: "prompt-volume-set",
                       frame: ScalarControl.promptVolumeFrame(clamped),
                       confirmSpecID: "prompt-volume-confirm", confirmGet: 0x0319,
                       logLine: "SET volume dos avisos \(clamped) (0320) + releitura 0319 colocados na fila")
    }

    /// Cena ANC (v0.4.0, Adaptive liberado): sequência documentada
    /// num toque só, sem repetição automática — SET 0365 (1 para
    /// Adaptive, 0 para Indoor/Outdoor/Traffic), SET 0325 da cena,
    /// releitura 0364 e releitura 0324. Confirmação: Adaptive se
    /// 8364=1 e/ou cena 11 ativa; demais cenas só se 8364=0 E a
    /// cena alvo ativa. Diferencial do Adaptive confirmado neste
    /// aparelho em 2026-12-10 (oficial: cena 11 + 8364=00 01).
    func setANCScene(code: UInt8) {
        guard canSendControl else {
            logger.log("INFO", "Envio de cena ANC recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        let adaptive = code == ScalarControl.adaptiveSceneCode
        let label = adaptive ? "Adaptive" : String(format: "cena ANC %02X", code)
        ancSceneSendState = .sending(label)
        pendingSceneCode = code
        pendingSceneEnvOn = adaptive
        pendingEnvResult = nil
        pendingSceneResult = nil
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: "anc-env-set", getCommand: 0x0364,
            data: ScalarControl.adaptiveFrame(on: adaptive), expectsReply: false))
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: "anc-scene-set", getCommand: 0x0324,
            data: ScalarControl.ancSceneFrame(code: code), expectsReply: false))
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: "anc-env-confirm", getCommand: 0x0364,
            data: PeatsProtocol.frame(command: 0x0364)))
        queue.enqueue(DiagnosticQueue.Item(
            id: UUID(), specID: "anc-scene-confirm", getCommand: 0x0324,
            data: PeatsProtocol.frame(command: 0x0324)))
        logger.log("FILA", "SET adaptativo \(adaptive ? 1 : 0) (0365) + SET cena ANC \(String(format: "%02X", code)) (0325) + releituras 0364/0324 colocados na fila")
        drainQueue()
    }

    /// Toggle Adaptive em Controls: ligar é a cena Adaptive;
    /// desligar envia só 0365=00 e confirma por 8364=0 (sem forçar
    /// uma cena — o comportamento do oficial ao desligar o switch
    /// não foi capturado).
    func setAdaptiveEnabled(on: Bool) {
        if on {
            setANCScene(code: ScalarControl.adaptiveSceneCode)
            return
        }
        guard canSendControl else {
            logger.log("INFO", "Envio de adaptativo recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        ancSceneSendState = .sending("Adaptive off")
        pendingSceneCode = 0
        pendingSceneEnvOn = false
        pendingEnvResult = nil
        pendingSceneResult = true // sem releitura de cena neste caminho
        enqueueControl(setSpecID: "anc-env-set",
                       frame: ScalarControl.adaptiveFrame(on: false),
                       confirmSpecID: "anc-env-confirm", confirmGet: 0x0364,
                       logLine: "SET adaptativo 0 (0365) + releitura 0364 colocados na fila")
    }

    private var pendingSceneCode: UInt8?
    private var pendingSceneEnvOn = false
    private var pendingEnvResult: Bool?
    private var pendingSceneResult: Bool?

    private func finishSceneConfirmationIfReady() {
        guard pendingSceneCode != nil,
              let env = pendingEnvResult, let scene = pendingSceneResult,
              case .awaitingConfirmation(let label) = ancSceneSendState else { return }
        let confirmed = pendingSceneEnvOn ? (env || scene) : (env && scene)
        if confirmed {
            ancSceneSendState = .confirmed(label)
            Haptics.success()
            logger.log("INFO", "Controle \(label) confirmado pela releitura (adaptativo=\(env), cena=\(scene))")
        } else {
            ancSceneSendState = .failed(label, "releitura não mostrou o estado alvo (adaptativo=\(env), cena=\(scene))")
            logger.log("ERRO", "Controle \(label) não confirmado pela releitura (adaptativo=\(env), cena=\(scene)). Sem reenvio automático.")
        }
        pendingSceneCode = nil
        pendingEnvResult = nil
        pendingSceneResult = nil
    }

    /// specID (set ou confirm) -> estado correspondente, para
    /// transições e falhas genéricas da fila.
    private func controlState(forSpecID specID: String) -> ControlSendState? {
        switch specID {
        case "touch-set", "touch-confirm": return touchSendState
        case "prompt-volume-set", "prompt-volume-confirm": return promptVolumeSendState
        case "anc-env-set", "anc-scene-set", "anc-env-confirm", "anc-scene-confirm": return ancSceneSendState
        default: return nil
        }
    }

    private func setControlState(_ state: ControlSendState, forSpecID specID: String) {
        switch specID {
        case "touch-set", "touch-confirm": touchSendState = state
        case "prompt-volume-set", "prompt-volume-confirm": promptVolumeSendState = state
        case "anc-env-set", "anc-scene-set", "anc-env-confirm", "anc-scene-confirm": ancSceneSendState = state
        default: break
        }
    }

    private func failControlSend(forSpecID specID: String, reason: String, force: Bool = false) {
        // Sequência de cena/adaptativo: uma etapa que falha não decide
        // sozinha — as releituras restantes ainda podem confirmar (ou
        // não). Registra o resultado parcial e segue; desconexão
        // (force) decide na hora.
        if !force, pendingSceneCode != nil,
           ["anc-env-set", "anc-scene-set", "anc-env-confirm", "anc-scene-confirm"].contains(specID) {
            logger.log("ERRO", "Etapa \(specID) da sequência de cena falhou: \(reason). Aguardando releituras restantes, sem reenvio.")
            if specID == "anc-env-confirm" { pendingEnvResult = false }
            if specID == "anc-scene-confirm" { pendingSceneResult = false }
            if case .sending(let label) = ancSceneSendState {
                ancSceneSendState = .awaitingConfirmation(label)
            }
            finishSceneConfirmationIfReady()
            return
        }
        guard let state = controlState(forSpecID: specID),
              state.isInProgress, let label = state.targetLabel else { return }
        setControlState(.failed(label, reason), forSpecID: specID)
        if specID.hasPrefix("anc-") { pendingSceneCode = nil }
        logger.log("ERRO", "Controle \(label) não confirmado: \(reason). Sem reenvio automático.")
    }

    private func failControlSendsInProgress(reason: String) {
        for specID in ["touch-set", "prompt-volume-set", "anc-scene-set"] {
            failControlSend(forSpecID: specID, reason: reason, force: true)
        }
    }

    /// Avalia a releitura de um controle. Só decide se ainda aguardava
    /// confirmação. Alvo derivado do rótulo não é usado: o valor alvo
    /// é relido do estado? Não — guardamos o alvo no fechamento via
    /// payload esperado registrado em pendingControlTargets.
    private var pendingControlTargets: [String: UInt8] = [:]

    private func evaluateControlConfirmation(specID: String, payload: [UInt8]) {
        // Releituras da sequência de cena/adaptativo decidem juntas.
        if specID == "anc-env-confirm" || specID == "anc-scene-confirm" {
            guard pendingSceneCode != nil,
                  case .awaitingConfirmation = ancSceneSendState else { return }
            if specID == "anc-env-confirm" {
                pendingEnvResult = ScalarControl.scalarConfirmed(
                    payload: payload, target: pendingSceneEnvOn ? 1 : 0)
            } else if let code = pendingSceneCode {
                pendingSceneResult = ScalarControl.sceneConfirmed(
                    payload: payload, targetCode: code)
            }
            finishSceneConfirmationIfReady()
            return
        }
        guard let state = controlState(forSpecID: specID),
              case .awaitingConfirmation(let label) = state,
              let target = pendingControlTargets[specID] else { return }
        let confirmed = ScalarControl.scalarConfirmed(payload: payload, target: target)
        if confirmed {
            setControlState(.confirmed(label), forSpecID: specID)
            Haptics.success()
            logger.log("INFO", "Controle \(label) confirmado pela releitura = \(PeatsProtocol.hex(payload))")
        } else {
            failControlSend(forSpecID: specID,
                            reason: "releitura = \(PeatsProtocol.hex(payload)), esperado valor \(target)")
        }
        pendingControlTargets[specID] = nil
    }


    // MARK: - Bateria (módulo BatteryMonitor, v0.2.7)
    //
    // Só GETs já validados (firmware 0309 + baterias 0306/0307/0323),
    // pela fila existente. Leitura automática ao ficar ready e
    // polling em primeiro plano com fila ociosa. Nenhum comando
    // novo, nenhuma escrita desconhecida.
    //
    // v0.5.0 — por que parecia precisar de refresh manual: o ciclo
    // era de 90s e, se a fila estivesse ocupada no instante do
    // tick, a leitura era pulada e só tentava de novo 90s depois
    // (até ~3 min sem atualizar); voltar ao primeiro plano também
    // não lia, só remarcava. Agora: ciclo de 60s, retry curto de
    // 15s quando a fila está ocupada e leitura imediata ao voltar
    // ao primeiro plano. Três GETs curtos por minuto não sobrecarregam
    // a conexão nem o fone; notificações espontâneas continuam
    // atualizando a UI na hora.

    /// specID -> componente, para leituras de bateria enfileiradas
    /// (automáticas/manuais) e para as do diagnóstico (battery-a/b/c).
    private func batteryComponent(forSpecID specID: String) -> BatteryComponent? {
        switch specID {
        case "battery-left", "battery-a": return .left
        case "battery-right", "battery-b": return .right
        case "battery-case", "battery-c": return .case_
        default: return nil
        }
    }

    private func batterySpecID(for component: BatteryComponent) -> String {
        switch component {
        case .left: return "battery-left"
        case .right: return "battery-right"
        case .case_: return "battery-case"
        }
    }

    private func enqueueBatteryReads(source: BatterySource, includeFirmware: Bool) {
        if includeFirmware {
            queue.enqueue(DiagnosticQueue.Item(
                id: UUID(), specID: "firmware-auto", getCommand: 0x0309,
                data: PeatsProtocol.frame(command: 0x0309)))
        }
        for component in BatteryComponent.allCases {
            let specID = batterySpecID(for: component)
            batteryReadSources[specID] = source
            queue.enqueue(DiagnosticQueue.Item(
                id: UUID(), specID: specID, getCommand: component.getCommand,
                data: PeatsProtocol.frame(command: component.getCommand)))
        }
        if includeFirmware {
            // Estado atual dos controles (somente leitura) para a UI
            // não fingir estado: modo/cenas ANC, toque, volume dos
            // avisos e ANC adaptativo.
            for (specID, get) in [("state-anc-mode", UInt16(0x0310)),
                                  ("state-anc-level", UInt16(0x0324)),
                                  ("state-touch", UInt16(0x0312)),
                                  ("state-prompt-volume", UInt16(0x0319)),
                                  ("state-anc-env", UInt16(0x0364)),
                                  ("state-custom-keys", UInt16(0x03AA))] {
                queue.enqueue(DiagnosticQueue.Item(
                    id: UUID(), specID: specID, getCommand: get,
                    data: PeatsProtocol.frame(command: get)))
            }
        }
        logger.log("FILA", "Leituras de bateria (\(source.label)) colocadas na fila: GET 0306/0307/0323\(includeFirmware ? " + firmware 0309 + estado dos controles" : "")")
        drainQueue()
    }

    /// Ao ficar ready: firmware + 3 baterias, sem precisar do
    /// diagnóstico manual. Depois, polling de 60s.
    private func startBatteryMonitoring() {
        guard !batteryMonitoringActive else { return }
        batteryMonitoringActive = true
        if canPollBattery {
            enqueueBatteryReads(source: .periodic, includeFirmware: true)
            scheduleBatteryPoll()
        } else {
            scheduleBatteryPoll(after: 15)
        }
    }

    private var canPollBattery: Bool {
        isReady && queue.isIdle && !isRunningDiagnostics
            && !ancModeSendState.isInProgress && !eqSendState.isInProgress
            && !controlSendInProgress
    }

    /// Tenta ler a bateria agora; fila ocupada agenda retry curto
    /// (15s) em vez de pular o ciclo inteiro.
    private func attemptBatteryPoll() {
        guard isReady, batteryMonitoringActive else { return }
        battery.refresh()
        if UIApplication.shared.applicationState == .active, canPollBattery {
            enqueueBatteryReads(source: .periodic, includeFirmware: false)
            scheduleBatteryPoll()
        } else {
            scheduleBatteryPoll(after: 15)
        }
    }

    private func stopBatteryMonitoring() {
        batteryMonitoringActive = false
        batteryPollTimer?.cancel()
        batteryPollTimer = nil
    }

    private func scheduleBatteryPoll(after seconds: TimeInterval = 60) {
        batteryPollTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            self?.attemptBatteryPoll()
        }
        batteryPollTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: timer)
    }

    /// Leitura manual (mantida para diagnóstico/uso interno; a UI
    /// não depende mais dela — polling automático v0.5.0).
    func refreshBattery() {
        guard canRefreshBattery else { return }
        enqueueBatteryReads(source: .manual, includeFirmware: false)
    }

    /// Pull-to-refresh (v0.6.2): puxar para baixo na página
    /// principal. Conectado, relê bateria + estado dos controles
    /// com os mesmos GETs validados (firmware 0309, baterias
    /// 0306/0307/0323, estados 0310/0324/0312/0319/0364/03AA)
    /// pela fila existente e só retorna quando a fila esvazia,
    /// para o spinner encerrar no fim real da releitura.
    /// Desconectado, procura/reconecta ao periférico conhecido —
    /// o gesto explícito pode procurar mesmo após desconexão
    /// manual. Nenhum SET é repetido, nenhum dado é inventado e
    /// a exclusão mútua com diagnóstico/envios é respeitada:
    /// com trabalho em andamento, aguarda a fila antes de reler.
    @MainActor
    func pullToRefresh() async {
        let busy: Bool = {
            switch connectionState {
            case .scanning, .connecting, .discovering,
                 .configuringNotifications:
                return true
            case .idle, .failed, .ready:
                return false
            }
        }()
        switch PullRefreshPolicy.action(
            isReady: isReady,
            isBusyConnectingOrScanning: busy,
            hasKnownPeripheral: knownPeripheralUUID != nil) {
        case .reread:
            logger.log("INFO", "Pull-to-refresh: relendo bateria e estados")
            await waitForQueueIdle(timeout: 30)
            if canRefreshBattery {
                enqueueBatteryReads(source: .manual, includeFirmware: true)
                scheduleBatteryPoll()
                await waitForQueueIdle(timeout: 30)
            }
        case .waitBusy:
            logger.log("INFO", "Pull-to-refresh: conexão/varredura em andamento, aguardando")
            await waitForConnectionSettled(timeout: 20)
            if isReady {
                await waitForQueueIdle(timeout: 30)
            }
        case .reconnectKnown:
            logger.log("INFO", "Pull-to-refresh: reconectando ao periférico conhecido")
            userDisconnectedManually = false
            if let knownID = knownPeripheralUUID,
               let known = central.retrievePeripherals(
                   withIdentifiers: [knownID]).first {
                connect(to: DiscoveredDevice(
                    id: known.identifier, name: known.name ?? "C30",
                    candidateReason: "periférico conhecido", rssi: 0,
                    peripheral: known), manual: true)
            } else {
                autoReconnectPending = true
                startScan(autoReconnect: true)
            }
            await waitForConnectionSettled(timeout: 20)
            if isReady {
                await waitForQueueIdle(timeout: 30)
            }
        case .scan:
            logger.log("INFO", "Pull-to-refresh: procurando o C30")
            startScan()
            await waitForConnectionSettled(timeout: 20)
            if isReady {
                await waitForQueueIdle(timeout: 30)
            }
        }
    }

    /// Aguarda a fila esvaziar (respostas/timeouts dos GETs),
    /// com teto para o spinner nunca travar.
    @MainActor
    private func waitForQueueIdle(timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !queue.isIdle, Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    /// Aguarda a conexão assentar (ready/falha/ocioso), com teto;
    /// a procura/conexão em si continua pelos timers existentes
    /// mesmo se o spinner encerrar antes.
    @MainActor
    private func waitForConnectionSettled(timeout: TimeInterval) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, !Task.isCancelled {
            switch connectionState {
            case .ready, .failed, .idle:
                return
            case .scanning, .connecting, .discovering,
                 .configuringNotifications:
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    /// Timeout/erro de uma leitura de bateria: sem leitura válida
    /// nesta sessão, o componente fica indisponível (sem inventar).
    private func noteBatteryReadFailed(_ item: DiagnosticQueue.Item) {
        guard let component = batteryComponent(forSpecID: item.specID) else { return }
        battery.markReadFailed(component, sessionID: battery.sessionID)
    }

    /// Grava o retrato para o widget (App Group) só com valores
    /// lidos nesta sessão; componente ainda não lido vai nil.
    private func publishBatterySnapshot(date: Date) {
        func sessionPercent(_ component: BatteryComponent) -> Int? {
            let reading = battery.reading(for: component)
            guard reading.sessionID == battery.sessionID else { return nil }
            return reading.percent
        }
        BatteryShared.save(BatterySnapshot(
            leftPercent: sessionPercent(.left),
            rightPercent: sessionPercent(.right),
            casePercent: sessionPercent(.case_),
            updatedAt: date))
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func drainQueue() {
        guard let peripheral, let characteristic = writeCharacteristic else { return }
        guard let item = queue.startNext() else {
            checkDiagnosticsFinished()
            return
        }
        readResults[item.specID] = .pending
        diagnosticPhase = "Sending query \(item.specID)…"
        logger.log("TX", "Enviado \(PeatsProtocol.hex(item.data)) (\(item.specID))",
                   characteristicUUID: characteristic.uuid.uuidString)
        guard characteristic.properties.contains(.write) else {
            // Sem Write não há callback para sincronizar: encerra com erro
            // em vez de fingir confirmação.
            _ = queue.handleWriteCallback(
                characteristicUUID: characteristic.uuid.uuidString,
                expectedCharacteristicUUID: BLEConstants.writeCharacteristic.uuidString,
                errorMessage: "característica sem propriedade Write")
            readResults[item.specID] = .writeError("característica sem propriedade Write")
            noteBatteryReadFailed(item)
            diagnosticPhase = "Write error"
            if item.specID == "anc-mode-set" || item.specID == "anc-mode-confirm" {
                failANCModeSend(reason: "característica sem propriedade Write")
            }
            failControlSend(forSpecID: item.specID, reason: "característica sem propriedade Write")
            if eqBandIndex(for: item.specID) != nil {
                failEQSend(reason: "característica sem propriedade Write")
            }
            drainQueue()
            return
        }
        peripheral.writeValue(item.data, for: characteristic, type: .withResponse)
        writeTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, let timedOut = self.queue.writeTimedOut(), timedOut.id == item.id else { return }
            self.logger.log("TIMEOUT", "Escrita sem callback (\(item.specID)); callback atrasado será ignorado")
            self.readResults[item.specID] = .writeError("timeout de escrita")
            self.noteBatteryReadFailed(item)
            self.diagnosticPhase = "Write timeout"
            if item.specID == "anc-mode-set" || item.specID == "anc-mode-confirm" {
                self.failANCModeSend(reason: "timeout de escrita")
            }
            self.failControlSend(forSpecID: item.specID, reason: "timeout de escrita")
            if self.eqBandIndex(for: item.specID) != nil {
                self.failEQSend(reason: "timeout de escrita")
            }
            self.drainQueue()
        }
        writeTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + BLEConstants.writeTimeout, execute: timer)
    }

    private func startReplyTimer(for item: DiagnosticQueue.Item) {
        replyTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, let timedOut = self.queue.replyTimedOut(), timedOut.id == item.id else { return }
            self.logger.log("TIMEOUT", "Sem resposta do fone para \(item.specID) (esperado \(String(format: "%04X", item.expectedReply)))")
            self.readResults[item.specID] = .noReply
            self.noteBatteryReadFailed(item)
            self.diagnosticPhase = "Reply timeout"
            if item.specID == "anc-mode-confirm" {
                self.failANCModeSend(reason: "releitura 0310 sem resposta (timeout)")
            }
            self.failControlSend(forSpecID: item.specID, reason: "releitura sem resposta (timeout)")
            self.drainQueue()
        }
        replyTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + BLEConstants.replyTimeout, execute: timer)
    }

    private func checkDiagnosticsFinished() {
        guard isRunningDiagnostics, queue.isIdle else { return }
        isRunningDiagnostics = false
        diagnosticPhase = "Done"
        lastUpdate = Date()
        logger.log("INFO", "Leituras de diagnóstico concluídas")
    }

    // MARK: - Respostas

    private func handle(_ packet: PeatsPacket) {
        logger.log("RX", "Resposta vendor \(packet.vendorHex) cmd \(packet.commandHex) payload \(PeatsProtocol.hex(packet.payload)) | bruto \(packet.rawHex)",
                   characteristicUUID: packet.characteristicUUID)

        // Item da fila que esta resposta concluiria (sem consumir ainda):
        // decide a fonte da leitura de bateria e se é espontânea.
        let associatedItem: DiagnosticQueue.Item? = {
            guard let item = queue.current,
                  queue.phase == .awaitingReply(itemID: item.id),
                  packet.vendor == item.expectedVendor,
                  packet.command == item.expectedReply,
                  packet.characteristicUUID.uppercased()
                    == BLEConstants.notifyCharacteristic.uuidString.uppercased()
            else { return nil }
            return item
        }()

        // Bateria: validação estrita ANTES de qualquer sobrescrita.
        // Pacote inválido/vendor errado/status != 00 nunca apaga a
        // leitura boa anterior nem vira percentual na tela; o bruto
        // já foi registrado no log acima.
        var batteryAccepted = false
        var batteryRejected = false
        if BatteryComponent.fromReplyCommand(packet.command) != nil {
            let source: BatterySource
            if let associatedItem {
                source = batteryReadSources[associatedItem.specID]
                    ?? (associatedItem.specID.hasPrefix("battery-") ? .diagnostic : .spontaneous)
            } else {
                source = .spontaneous
            }
            switch battery.ingest(
                command: packet.command, vendor: packet.vendor,
                characteristicUUID: packet.characteristicUUID,
                expectedCharacteristicUUID: BLEConstants.notifyCharacteristic.uuidString,
                payload: packet.payload, source: source,
                sessionID: battery.sessionID, date: packet.date) {
            case .accepted(let component, let percent):
                batteryAccepted = true
                observed[packet.command] = ObservedValue(
                    command: packet.command, payload: packet.payload, date: packet.date)
                lastUpdate = packet.date
                logger.log("INFO", "Bateria \(component.label.lowercased()) atualizada: \(percent)% (\(source.label))")
                publishBatterySnapshot(date: packet.date)
                LowBatteryNotifier.shared.evaluate(component: component, percent: percent)
            case .rejected(let component, let reason):
                batteryRejected = true
                logger.log("INFO", "Pacote de bateria (\(component.label.lowercased())) rejeitado: \(reason); leitura anterior preservada")
                if let associatedItem {
                    noteBatteryReadFailed(associatedItem)
                }
            case .notBattery:
                break
            }
        } else {
            observed[packet.command] = ObservedValue(command: packet.command, payload: packet.payload, date: packet.date)
            lastUpdate = packet.date
            if packet.command == 0x8309, packet.vendor == 0x000A,
               packet.characteristicUUID.uppercased()
                   == BLEConstants.notifyCharacteristic.uuidString.uppercased(),
               let firmware = ReadOnlyState.firmwareText(payload: packet.payload),
               firmware.hasPrefix("S22") {
                firmwareS22ConfirmedThisSession = true
            }
        }

        if let item = queue.handleReply(
            command: packet.command, vendor: packet.vendor,
            characteristicUUID: packet.characteristicUUID,
            expectedCharacteristicUUID: BLEConstants.notifyCharacteristic.uuidString) {
            replyTimer?.cancel()
            readResults[item.specID] = .replied(payloadHex: PeatsProtocol.hex(packet.payload))
            diagnosticPhase = "Reply received (\(item.specID))"
            logger.log("INFO", "Resposta associada à consulta \(item.specID); significado do payload ainda é hipótese")
            if item.specID == "anc-mode-confirm" {
                evaluateANCModeConfirmation(payload: packet.payload)
            }
            evaluateControlConfirmation(specID: item.specID, payload: packet.payload)
            drainQueue()
        } else if !batteryAccepted && !batteryRejected {
            logger.log("INFO", "Resposta não associada a consulta pendente (comando/vendor/característica não conferem, fora de ordem ou espontânea); registrada sem concluir nada")
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = central.state
        logger.log("INFO", "Estado Bluetooth: \(central.state.rawValue)")
        if central.state == .poweredOn {
            attemptAutoReconnect()
            return
        }
        // Bluetooth indisponível: invalida imediatamente qualquer estado de
        // conexão (inclusive ready), cancela o trabalho pendente e descarta
        // a referência ao periférico para callbacks antigos não alterarem
        // uma sessão futura. Sem reconexão automática.
        scanTimer?.cancel()
        connectTimer?.cancel()
        stopBatteryMonitoring()
        cancelPendingWork(reason: "Bluetooth indisponível")
        battery.endSession()
        notifyEnabled = false
        writeCharacteristic = nil
        peripheral = nil
        parser.reset()
        devices.removeAll()
        switch central.state {
        case .poweredOff:
            connectionState = .failed("Bluetooth desligado")
        case .unauthorized:
            connectionState = .failed("sem permissão de Bluetooth")
        case .unsupported:
            connectionState = .failed("Bluetooth não suportado neste aparelho")
        case .resetting:
            connectionState = .failed("Bluetooth reiniciando; tente de novo")
        case .unknown:
            connectionState = .idle
        case .poweredOn:
            break
        @unknown default:
            connectionState = .failed("Bluetooth indisponível")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name
            ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? ""
        guard !name.isEmpty else { return }
        let upper = name.uppercased()
        var reasons: [String] = []
        if upper == "SP1076A" { reasons.append("nome observado no scan") }
        if upper.contains("SOUNDPEATS") { reasons.append("nome contém SOUNDPEATS") }
        if upper.contains("C30") { reasons.append("nome contém C30") }
        if let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           manufacturer.count >= 4 {
            let bytes = [UInt8](manufacturer)
            if bytes[2] == 0x53 { reasons.append("fabricante indica código S\(bytes[3]) (não confirmado)") }
        }
        guard !reasons.isEmpty else { return }
        // Diagnóstico (v0.4.0): manufacturer data redigido no log de
        // scan, uma vez por aparelho por varredura, para investigar
        // bateria pré-conexão. Endereço nunca registrado (ver
        // AdvertisementLog). Nada disso aparece na UI normal.
        if let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           !loggedAdvertisementIDs.contains(peripheral.identifier) {
            loggedAdvertisementIDs.insert(peripheral.identifier)
            logger.log("SCAN", AdvertisementLog.redactedManufacturerDescription([UInt8](manufacturer)))
        }
        let device = DiscoveredDevice(id: peripheral.identifier, name: name,
                                      candidateReason: reasons.joined(separator: "; "),
                                      rssi: RSSI.intValue, peripheral: peripheral)
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            devices[index] = device
        } else {
            devices.append(device)
        }
        devices.sort { $0.rssi > $1.rssi }
        if autoReconnectPending,
           peripheral.identifier == knownPeripheralUUID || upper == "SP1076A" {
            logger.log("INFO", "Reconexão automática: periférico conhecido encontrado no scan")
            connect(to: device, manual: false)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === self.peripheral else { return }
        connectTimer?.cancel()
        // Nova conexão, nova sessão da fila: nenhum callback atrasado da
        // conexão anterior pode ser confundido com confirmação legítima.
        queue.beginNewSession()
        battery.beginSession()
        // Conexão de fato estabelecida: este é o periférico
        // conhecido para a reconexão automática futura.
        knownPeripheralUUID = peripheral.identifier
        firmwareS22ConfirmedThisSession = false
        logger.log("INFO", "Nova sessão da fila de diagnóstico (callbacks antigos descartados)")
        connectionState = .discovering
        logger.log("INFO", "Conectado; descobrindo todos os serviços (somente leitura de descoberta)")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        stopBatteryMonitoring()
        cancelPendingWork(reason: "desconexão")
        battery.endSession()
        notifyEnabled = false
        writeCharacteristic = nil
        parser.reset()
        if case .failed = connectionState {} else { connectionState = .idle }
        logger.log("INFO", "Desconectado\(error.map { ": \($0.localizedDescription)" } ?? "")")
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        connectTimer?.cancel()
        connectionState = .failed("não foi possível conectar; feche o app oficial e tente de novo")
        logger.log("ERRO", "Falha ao conectar: \(error?.localizedDescription ?? "?")")
    }
}

// MARK: - CBPeripheralDelegate

extension BLEManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        if let error {
            connectionState = .failed("erro ao descobrir serviços")
            logger.log("ERRO", "Descoberta de serviços: \(error.localizedDescription)")
            return
        }
        let services = peripheral.services ?? []
        logger.log("INFO", "Serviços: \(services.map { $0.uuid.uuidString }.joined(separator: ", "))")
        for service in services {
            // Descoberta é somente leitura. Nunca escrevemos nem assinamos
            // notify fora de 1101/1102 — em especial, nada em FF12.
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === self.peripheral else { return }
        let characteristics = service.characteristics ?? []
        let info = DiscoveredServiceInfo(
            id: service.uuid.uuidString,
            characteristics: characteristics.map {
                "\($0.uuid.uuidString) [\(propertyNames($0.properties))]"
            }
        )
        servicesInfo.removeAll { $0.id == info.id }
        servicesInfo.append(info)
        servicesInfo.sort { $0.id < $1.id }
        logger.log("INFO", "Serviço \(info.id): \(info.characteristics.joined(separator: "; "))")

        guard service.uuid == BLEConstants.controlService else { return }
        for characteristic in characteristics {
            if characteristic.uuid == BLEConstants.writeCharacteristic {
                writeCharacteristic = characteristic
            }
            if characteristic.uuid == BLEConstants.notifyCharacteristic {
                connectionState = .configuringNotifications
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
        if writeCharacteristic == nil {
            connectionState = .failed("característica de escrita 1101 não encontrada")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard characteristic.uuid == BLEConstants.notifyCharacteristic else { return }
        if let error {
            notifyEnabled = false
            connectionState = .failed("não foi possível habilitar notificações em 1102")
            logger.log("ERRO", "Notify 1102: \(error.localizedDescription)")
            return
        }
        notifyEnabled = characteristic.isNotifying
        logger.log("INFO", "Notify em 1102: \(notifyEnabled ? "habilitado e confirmado" : "desabilitado")")
        if notifyEnabled, writeCharacteristic != nil {
            connectionState = .ready(peripheral.name ?? "fone")
            startBatteryMonitoring()
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral else { return }
        if let error {
            logger.log("ERRO", "Leitura/notificação: \(error.localizedDescription)",
                       characteristicUUID: characteristic.uuid.uuidString)
            return
        }
        guard let data = characteristic.value else { return }
        for event in parser.append([UInt8](data), characteristicUUID: characteristic.uuid.uuidString) {
            switch event {
            case .packet(let packet):
                handle(packet)
            case .unknown(let bytes, let reason):
                logger.log("RX", "Bytes desconhecidos (\(reason)): \(PeatsProtocol.hex(bytes))",
                           characteristicUUID: characteristic.uuid.uuidString)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === self.peripheral else { return }
        let result = queue.handleWriteCallback(
            characteristicUUID: characteristic.uuid.uuidString,
            expectedCharacteristicUUID: BLEConstants.writeCharacteristic.uuidString,
            errorMessage: error?.localizedDescription)
        switch result {
        case .accepted(let item):
            writeTimer?.cancel()
            if item.expectsReply {
                diagnosticPhase = "Awaiting reply (\(item.specID))…"
                logger.log("INFO", "Escrita confirmada pelo CoreBluetooth (\(item.specID)) — isto NÃO confirma execução pelo fone; prazo de resposta iniciado agora",
                           characteristicUUID: characteristic.uuid.uuidString)
                startReplyTimer(for: item)
            } else if let bandIndex = eqBandIndex(for: item.specID) {
                // Frame de EQ: sem ACK/leitura conhecidos. Escrita
                // confirmada só avança; no fim, "enviado" sem confirmação.
                if case .sending(_, let presetName, let offsets) = eqSendState {
                    if bandIndex == EQModel.bands.count - 1 {
                        eqSendState = .sent(presetName: presetName, offsets: offsets)
                        logger.log("INFO", "EQ enviado (9/9 frames escritos) — sem confirmação de leitura; confira pelo som/app oficial")
                    } else {
                        eqSendState = .sending(bandIndex: bandIndex + 1, presetName: presetName, offsets: offsets)
                    }
                }
                logger.log("INFO", "Escrita do frame de EQ confirmada pelo CoreBluetooth (\(item.specID)) — isto NÃO confirma execução pelo fone",
                           characteristicUUID: characteristic.uuid.uuidString)
                drainQueue()
            } else {
                // SET sem ACK esperado (modo ANC ou controle v0.2.8):
                // escrita confirmada NÃO é execução; a releitura decide.
                if item.specID == "anc-mode-set",
                   case .sending(let mode) = ancModeSendState {
                    ancModeSendState = .awaitingConfirmation(mode)
                }
                if let state = controlState(forSpecID: item.specID),
                   case .sending(let label) = state {
                    setControlState(.awaitingConfirmation(label), forSpecID: item.specID)
                }
                logger.log("INFO", "Escrita do SET confirmada pelo CoreBluetooth (\(item.specID)) — isto NÃO confirma execução pelo fone; aguardando releitura",
                           characteristicUUID: characteristic.uuid.uuidString)
                drainQueue()
            }
        case .failed(let item, let message):
            writeTimer?.cancel()
            logger.log("ERRO", "Escrita falhou (\(item.specID)): \(message)",
                       characteristicUUID: characteristic.uuid.uuidString)
            readResults[item.specID] = .writeError(message)
            noteBatteryReadFailed(item)
            diagnosticPhase = "Write error"
            if item.specID == "anc-mode-set" || item.specID == "anc-mode-confirm" {
                failANCModeSend(reason: "erro de escrita: \(message)")
            }
            failControlSend(forSpecID: item.specID, reason: "erro de escrita: \(message)")
            if eqBandIndex(for: item.specID) != nil {
                failEQSend(reason: "erro de escrita: \(message)")
            }
            drainQueue()
        case .ignoredStale:
            logger.log("INFO", "Callback de escrita atrasado ignorado (não conclui comando novo)",
                       characteristicUUID: characteristic.uuid.uuidString)
        case .ignoredWrongCharacteristic:
            logger.log("ERRO", "Callback de escrita de característica inesperada ignorado",
                       characteristicUUID: characteristic.uuid.uuidString)
        case .ignoredNoPendingWrite:
            logger.log("INFO", "Callback de escrita sem operação pendente ignorado",
                       characteristicUUID: characteristic.uuid.uuidString)
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        // Não usamos escrita sem resposta; nada a retomar aqui.
        logger.log("INFO", "peripheralIsReady recebido (sem uso: escrita é com resposta)")
    }

    private func propertyNames(_ properties: CBCharacteristicProperties) -> String {
        var names: [String] = []
        if properties.contains(.read) { names.append("Read") }
        if properties.contains(.write) { names.append("Write") }
        if properties.contains(.writeWithoutResponse) { names.append("WriteWithoutResponse") }
        if properties.contains(.notify) { names.append("Notify") }
        if properties.contains(.indicate) { names.append("Indicate") }
        return names.joined(separator: ", ")
    }
}
