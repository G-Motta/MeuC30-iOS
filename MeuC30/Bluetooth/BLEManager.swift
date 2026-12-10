import Combine
import CoreBluetooth
import Foundation
import UIKit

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
/// SET documentado + releitura: desativar toque (0313), dois
/// aparelhos (0315), volume dos avisos (0320) e cenas ANC (0325).
/// Um envio por toque, sem reenvio automático. Encontrar fones,
/// modo filme e modo jogo foram removidos a pedido do usuário.
/// ANC adaptativo segue somente leitura (SET não confirmado para
/// este aparelho, não inferido); gestos não liberados.
final class BLEManager: NSObject, ObservableObject {
    @Published var bluetoothState: CBManagerState = .unknown
    @Published var connectionState: ConnectionState = .idle
    @Published var devices: [DiscoveredDevice] = []
    @Published var notifyEnabled = false
    @Published var servicesInfo: [DiscoveredServiceInfo] = []
    @Published var observed: [UInt16: ObservedValue] = [:]
    @Published var readResults: [String: ReadResult] = [:]
    @Published var isRunningDiagnostics = false
    @Published var diagnosticPhase = "Parado"
    @Published var lastUpdate: Date?
    /// Estado do envio de modo ANC (validado no hardware na v0.2.5).
    @Published var ancModeSendState: ANCModeSendState = .idle
    /// Estado do envio de EQ (validado no hardware na v0.2.6).
    @Published var eqSendState: EQSendState = .idle
    /// Estados dos controles liberados na v0.2.8 (releitura confirma).
    @Published var touchSendState: ControlSendState = .idle
    @Published var multipointSendState: ControlSendState = .idle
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
    private var cancellables: Set<AnyCancellable> = []

    var isReady: Bool {
        if case .ready = connectionState { return notifyEnabled && writeCharacteristic != nil }
        return false
    }

    /// Botões de modo ANC só habilitam com conexão pronta (notify 1102
    /// confirmado), firmware S22 lido nesta sessão e nada em andamento.
    var controlSendInProgress: Bool {
        touchSendState.isInProgress || multipointSendState.isInProgress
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
            .sink { [weak self] _ in self?.batteryPollTimer?.cancel() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(
            for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                guard let self, self.isReady else { return }
                self.battery.refresh()
                self.scheduleBatteryPoll()
            }
            .store(in: &cancellables)
    }

    // MARK: - Scan / conexão

    func startScan() {
        guard central.state == .poweredOn else {
            connectionState = .failed("Bluetooth desligado ou sem permissão")
            return
        }
        devices.removeAll()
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

    func connect(to device: DiscoveredDevice) {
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
            self.disconnect()
            self.connectionState = .failed("timeout ao conectar; feche o app oficial e tente de novo")
        }
        connectTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + BLEConstants.connectTimeout, execute: timer)
    }

    func disconnect() {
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
            diagnosticPhase = "Erro: \(reason)"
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
        diagnosticPhase = "Na fila"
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

    func applyEQ(offsets: [Double]) {
        guard canApplyEQ else {
            logger.log("INFO", "Aplicar EQ recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        let clamped = EQModel.clamped(offsets)
        eqSendState = .sending(bandIndex: 0, offsets: clamped)
        for (index, frame) in EQApply.frames(offsets: clamped).enumerated() {
            queue.enqueue(DiagnosticQueue.Item(
                id: UUID(), specID: "eq-band-\(index + 1)", getCommand: EQApply.command,
                data: frame, expectsReply: false))
        }
        logger.log("FILA", "Aplicar EQ: 9 frames 0E02 (vendor 001D) colocados na fila; ajustes \(clamped.map { EQModel.formattedDB($0) }.joined(separator: ", "))")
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
        guard case .sending(let bandIndex, _) = eqSendState else { return }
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

    func setMultipoint(on: Bool) {
        guard canSendControl else {
            logger.log("INFO", "Envio de dois aparelhos recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        let label = "dois aparelhos \(on ? "ligado" : "desligado")"
        multipointSendState = .sending(label)
        pendingControlTargets["multipoint-confirm"] = on ? 1 : 0
        enqueueControl(setSpecID: "multipoint-set",
                       frame: ScalarControl.multipointFrame(on: on),
                       confirmSpecID: "multipoint-confirm", confirmGet: 0x0314,
                       logLine: "SET dois aparelhos \(on ? 1 : 0) (0315) + releitura 0314 colocados na fila; pode desconectar/reconfigurar")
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

    func setANCScene(code: UInt8) {
        guard canSendControl else {
            logger.log("INFO", "Envio de cena ANC recusado: requer conexão pronta, notify confirmado e firmware S22 lido nesta sessão")
            return
        }
        let label = String(format: "cena ANC %02X", code)
        ancSceneSendState = .sending(label)
        pendingControlTargets["anc-scene-confirm"] = code
        enqueueControl(setSpecID: "anc-scene-set",
                       frame: ScalarControl.ancSceneFrame(code: code),
                       confirmSpecID: "anc-scene-confirm", confirmGet: 0x0324,
                       logLine: "SET cena ANC \(String(format: "%02X", code)) (0325) + releitura 0324 colocados na fila")
    }

    /// specID (set ou confirm) -> estado correspondente, para
    /// transições e falhas genéricas da fila.
    private func controlState(forSpecID specID: String) -> ControlSendState? {
        switch specID {
        case "touch-set", "touch-confirm": return touchSendState
        case "multipoint-set", "multipoint-confirm": return multipointSendState
        case "prompt-volume-set", "prompt-volume-confirm": return promptVolumeSendState
        case "anc-scene-set", "anc-scene-confirm": return ancSceneSendState
        default: return nil
        }
    }

    private func setControlState(_ state: ControlSendState, forSpecID specID: String) {
        switch specID {
        case "touch-set", "touch-confirm": touchSendState = state
        case "multipoint-set", "multipoint-confirm": multipointSendState = state
        case "prompt-volume-set", "prompt-volume-confirm": promptVolumeSendState = state
        case "anc-scene-set", "anc-scene-confirm": ancSceneSendState = state
        default: break
        }
    }

    private func failControlSend(forSpecID specID: String, reason: String) {
        guard let state = controlState(forSpecID: specID),
              state.isInProgress, let label = state.targetLabel else { return }
        setControlState(.failed(label, reason), forSpecID: specID)
        logger.log("ERRO", "Controle \(label) não confirmado: \(reason). Sem reenvio automático.")
    }

    private func failControlSendsInProgress(reason: String) {
        for specID in ["touch-set", "multipoint-set", "prompt-volume-set", "anc-scene-set"] {
            failControlSend(forSpecID: specID, reason: reason)
        }
    }

    /// Avalia a releitura de um controle. Só decide se ainda aguardava
    /// confirmação. Alvo derivado do rótulo não é usado: o valor alvo
    /// é relido do estado? Não — guardamos o alvo no fechamento via
    /// payload esperado registrado em pendingControlTargets.
    private var pendingControlTargets: [String: UInt8] = [:]

    private func evaluateControlConfirmation(specID: String, payload: [UInt8]) {
        guard let state = controlState(forSpecID: specID),
              case .awaitingConfirmation(let label) = state,
              let target = pendingControlTargets[specID] else { return }
        let confirmed = specID == "anc-scene-confirm"
            ? ScalarControl.sceneConfirmed(payload: payload, targetCode: target)
            : ScalarControl.scalarConfirmed(payload: payload, target: target)
        if confirmed {
            setControlState(.confirmed(label), forSpecID: specID)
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
    // pela fila existente. Leitura automática ao ficar ready, polling
    // de 90s em primeiro plano com fila ociosa, e botão manual.
    // Nenhum comando novo, nenhuma escrita desconhecida.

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
            // não fingir estado: modo/cenas ANC, toque, dois
            // aparelhos, volume dos avisos e ANC adaptativo.
            for (specID, get) in [("state-anc-mode", UInt16(0x0310)),
                                  ("state-anc-level", UInt16(0x0324)),
                                  ("state-touch", UInt16(0x0312)),
                                  ("state-multipoint", UInt16(0x0314)),
                                  ("state-prompt-volume", UInt16(0x0319)),
                                  ("state-anc-env", UInt16(0x0364))] {
                queue.enqueue(DiagnosticQueue.Item(
                    id: UUID(), specID: specID, getCommand: get,
                    data: PeatsProtocol.frame(command: get)))
            }
        }
        logger.log("FILA", "Leituras de bateria (\(source.label)) colocadas na fila: GET 0306/0307/0323\(includeFirmware ? " + firmware 0309 + estado dos controles" : "")")
        drainQueue()
    }

    /// Ao ficar ready: firmware + 3 baterias, sem precisar do
    /// diagnóstico manual. Depois, polling de 90s.
    private func startBatteryMonitoring() {
        guard !batteryMonitoringActive else { return }
        batteryMonitoringActive = true
        if queue.isIdle, !isRunningDiagnostics,
           !ancModeSendState.isInProgress, !eqSendState.isInProgress,
           !controlSendInProgress {
            enqueueBatteryReads(source: .periodic, includeFirmware: true)
        }
        scheduleBatteryPoll()
    }

    private func stopBatteryMonitoring() {
        batteryMonitoringActive = false
        batteryPollTimer?.cancel()
        batteryPollTimer = nil
    }

    private func scheduleBatteryPoll() {
        batteryPollTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, self.isReady, self.batteryMonitoringActive else { return }
            self.battery.refresh()
            if UIApplication.shared.applicationState == .active,
               self.queue.isIdle, !self.isRunningDiagnostics,
               !self.ancModeSendState.isInProgress, !self.eqSendState.isInProgress,
               !self.controlSendInProgress {
                self.enqueueBatteryReads(source: .periodic, includeFirmware: false)
            }
            self.scheduleBatteryPoll()
        }
        batteryPollTimer = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 90, execute: timer)
    }

    /// Botão "Atualizar bateria".
    func refreshBattery() {
        guard canRefreshBattery else { return }
        enqueueBatteryReads(source: .manual, includeFirmware: false)
    }

    /// Timeout/erro de uma leitura de bateria: sem leitura válida
    /// nesta sessão, o componente fica indisponível (sem inventar).
    private func noteBatteryReadFailed(_ item: DiagnosticQueue.Item) {
        guard let component = batteryComponent(forSpecID: item.specID) else { return }
        battery.markReadFailed(component, sessionID: battery.sessionID)
    }

    private func drainQueue() {
        guard let peripheral, let characteristic = writeCharacteristic else { return }
        guard let item = queue.startNext() else {
            checkDiagnosticsFinished()
            return
        }
        readResults[item.specID] = .pending
        diagnosticPhase = "Enviando consulta \(item.specID)…"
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
            diagnosticPhase = "Erro de escrita"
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
            self.diagnosticPhase = "Timeout de escrita"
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
            self.diagnosticPhase = "Timeout de resposta"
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
        diagnosticPhase = "Concluído"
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
            diagnosticPhase = "Resposta recebida (\(item.specID))"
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
        guard central.state != .poweredOn else { return }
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
        let device = DiscoveredDevice(id: peripheral.identifier, name: name,
                                      candidateReason: reasons.joined(separator: "; "),
                                      rssi: RSSI.intValue, peripheral: peripheral)
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            devices[index] = device
        } else {
            devices.append(device)
        }
        devices.sort { $0.rssi > $1.rssi }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === self.peripheral else { return }
        connectTimer?.cancel()
        // Nova conexão, nova sessão da fila: nenhum callback atrasado da
        // conexão anterior pode ser confundido com confirmação legítima.
        queue.beginNewSession()
        battery.beginSession()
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
                diagnosticPhase = "Aguardando resposta (\(item.specID))…"
                logger.log("INFO", "Escrita confirmada pelo CoreBluetooth (\(item.specID)) — isto NÃO confirma execução pelo fone; prazo de resposta iniciado agora",
                           characteristicUUID: characteristic.uuid.uuidString)
                startReplyTimer(for: item)
            } else if let bandIndex = eqBandIndex(for: item.specID) {
                // Frame de EQ: sem ACK/leitura conhecidos. Escrita
                // confirmada só avança; no fim, "enviado" sem confirmação.
                if case .sending(_, let offsets) = eqSendState {
                    if bandIndex == EQModel.bands.count - 1 {
                        eqSendState = .sent(offsets: offsets)
                        logger.log("INFO", "EQ enviado (9/9 frames escritos) — sem confirmação de leitura; confira pelo som/app oficial")
                    } else {
                        eqSendState = .sending(bandIndex: bandIndex + 1, offsets: offsets)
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
            diagnosticPhase = "Erro de escrita"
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
