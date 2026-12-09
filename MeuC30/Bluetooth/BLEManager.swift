import Combine
import CoreBluetooth
import Foundation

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
        case .ready(let name): return "Pronto para diagnóstico — \(name)"
        case .failed(let reason): return "Falha: \(reason)"
        }
    }
}

/// Gerencia BLE e o estado OBSERVADO do fone. Na v0.2.3 ele só envia leituras
/// de diagnóstico (GET) a pedido explícito do usuário. Não existe método de
/// alteração de estado: comandos SET/EQ/encontrar estão bloqueados.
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
    private var cancellables: Set<AnyCancellable> = []

    var isReady: Bool {
        if case .ready = connectionState { return notifyEnabled && writeCharacteristic != nil }
        return false
    }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
        // Repassa mudanças do logger para a interface atualizar o log ao vivo.
        logger.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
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
        cancelPendingWork(reason: "desconexão")
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
        notifyEnabled = false
        writeCharacteristic = nil
        parser.reset()
        if case .failed = connectionState {} else { connectionState = .idle }
        logger.log("INFO", "Desconectado (logs e últimas leituras preservados)")
    }

    private func cancelPendingWork(reason: String) {
        let affected = ([queue.current].compactMap { $0 } + queue.pending).map(\.specID)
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
        guard isReady, !isRunningDiagnostics else { return }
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
            diagnosticPhase = "Erro de escrita"
            drainQueue()
            return
        }
        peripheral.writeValue(item.data, for: characteristic, type: .withResponse)
        writeTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            guard let self, let timedOut = self.queue.writeTimedOut(), timedOut.id == item.id else { return }
            self.logger.log("TIMEOUT", "Escrita sem callback (\(item.specID)); callback atrasado será ignorado")
            self.readResults[item.specID] = .writeError("timeout de escrita")
            self.diagnosticPhase = "Timeout de escrita"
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
            self.diagnosticPhase = "Timeout de resposta"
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
        observed[packet.command] = ObservedValue(command: packet.command, payload: packet.payload, date: packet.date)
        lastUpdate = packet.date

        if let item = queue.handleReply(
            command: packet.command, vendor: packet.vendor,
            characteristicUUID: packet.characteristicUUID,
            expectedCharacteristicUUID: BLEConstants.notifyCharacteristic.uuidString) {
            replyTimer?.cancel()
            readResults[item.specID] = .replied(payloadHex: PeatsProtocol.hex(packet.payload))
            diagnosticPhase = "Resposta recebida (\(item.specID))"
            logger.log("INFO", "Resposta associada à consulta \(item.specID); significado do payload ainda é hipótese")
            drainQueue()
        } else {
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
        cancelPendingWork(reason: "Bluetooth indisponível")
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
        logger.log("INFO", "Nova sessão da fila de diagnóstico (callbacks antigos descartados)")
        connectionState = .discovering
        logger.log("INFO", "Conectado; descobrindo todos os serviços (somente leitura de descoberta)")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === self.peripheral else { return }
        cancelPendingWork(reason: "desconexão")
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
            diagnosticPhase = "Aguardando resposta (\(item.specID))…"
            logger.log("INFO", "Escrita confirmada pelo CoreBluetooth (\(item.specID)) — isto NÃO confirma execução pelo fone; prazo de resposta iniciado agora",
                       characteristicUUID: characteristic.uuid.uuidString)
            startReplyTimer(for: item)
        case .failed(let item, let message):
            writeTimer?.cancel()
            logger.log("ERRO", "Escrita falhou (\(item.specID)): \(message)",
                       characteristicUUID: characteristic.uuid.uuidString)
            readResults[item.specID] = .writeError(message)
            diagnosticPhase = "Erro de escrita"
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
