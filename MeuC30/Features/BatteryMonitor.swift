import Foundation

/// Módulo de bateria (v0.2.7), puro e testável: sem CBCentralManager,
/// relógio injetado. O BLEManager só alimenta eventos (pacotes, sessão,
/// falhas de leitura) e publica o estado.
///
/// Evidência (hardware do usuário, 2026-12-09): respostas proprietárias
/// 8306/8307 = 00 64 e 8323 = 00 1E, com app oficial mostrando
/// L 100% / R 100% / estojo 30% no mesmo momento. Logo 8323 = estojo
/// (confirmado); a ordem 8306/8307 = esquerdo/direito segue a
/// documentação aberta e ainda é hipótese (ambos estavam em 100%).
/// Não há Battery Service padrão (180F) neste aparelho e o iOS não
/// expõe a porcentagem que mostra de acessórios: o caminho é este
/// protocolo, só com os GETs já validados (0306/0307/0323).

enum BatteryComponent: CaseIterable, Equatable {
    case left
    case right
    case case_

    /// Comando de resposta (GET com bit alto).
    var replyCommand: UInt16 {
        switch self {
        case .left: return 0x8306
        case .right: return 0x8307
        case .case_: return 0x8323
        }
    }

    /// Consulta de leitura já validada neste aparelho.
    var getCommand: UInt16 {
        switch self {
        case .left: return 0x0306
        case .right: return 0x0307
        case .case_: return 0x0323
        }
    }

    var label: String {
        switch self {
        case .left: return "Left"
        case .right: return "Right"
        case .case_: return "Case"
        }
    }

    /// Estojo confirmado contra o app oficial; ordem E/D é hipótese
    /// até os percentuais diferirem e serem casados com o oficial.
    var confidence: ValidationStatus {
        switch self {
        case .case_: return .confirmed
        case .left, .right: return .hypothesis
        }
    }

    static func fromReplyCommand(_ command: UInt16) -> BatteryComponent? {
        allCases.first { $0.replyCommand == command }
    }
}

enum BatterySource: Equatable {
    case diagnostic
    case periodic
    case spontaneous
    case manual

    var label: String {
        switch self {
        case .diagnostic: return "diagnóstico"
        case .periodic: return "leitura automática"
        case .spontaneous: return "notificação espontânea"
        case .manual: return "atualização manual"
        }
    }
}

/// Frescor honesto de cada componente. Percentual só é "atual" em
/// .confirmed; .stale mostra o último valor com horário, esmaecido;
/// .unknown/.unavailable mostram "Indisponível", sem número inventado
/// (estojo inclusive — nada de estimar pelas faixas do LED).
enum BatteryAvailability: Equatable {
    case unknown
    case unavailable
    case stale
    case confirmed
}

struct BatteryReading: Equatable {
    var percent: Int?
    var lastUpdated: Date?
    var source: BatterySource?
    var availability: BatteryAvailability
    var confidence: ValidationStatus
    /// Sessão BLE da última leitura válida (nil = nunca lido).
    var sessionID: Int?
}

struct BatteryMonitor {
    /// Conectado mas sem leitura há mais que isto = desatualizado.
    static let staleAfter: TimeInterval = 180
    /// Vendor esperado nas respostas de bateria.
    static let expectedVendor: UInt16 = 0x000A

    /// Relógio injetado para testes de frescor.
    var clock: () -> Date = { Date() }

    private(set) var sessionID = 0
    private(set) var isConnected = false
    private var readings: [BatteryComponent: BatteryReading]

    init(clock: @escaping () -> Date = { Date() }) {
        self.clock = clock
        readings = Dictionary(uniqueKeysWithValues: BatteryComponent.allCases.map {
            ($0, BatteryReading(percent: nil, lastUpdated: nil, source: nil,
                                availability: .unknown, confidence: $0.confidence,
                                sessionID: nil))
        })
    }

    /// Leitura efetiva agora: aplica o desatualizado por tempo sem
    /// mutar (a UI lê por aqui; `refresh()` materializa para o log).
    func reading(for component: BatteryComponent) -> BatteryReading {
        var reading = readings[component]!
        if reading.availability == .confirmed,
           let updated = reading.lastUpdated,
           clock().timeIntervalSince(updated) > Self.staleAfter {
            reading.availability = .stale
        }
        return reading
    }

    /// Materializa o stale por tempo (chamado no polling).
    mutating func refresh() {
        for component in BatteryComponent.allCases {
            readings[component] = reading(for: component)
        }
    }

    // MARK: - Sessão

    /// Nova conexão: valores de sessões anteriores continuam
    /// desatualizados até nova leitura — nunca voltam a "atual" sozinhos.
    mutating func beginSession() {
        sessionID += 1
        isConnected = true
        for component in BatteryComponent.allCases {
            var reading = readings[component]!
            if reading.percent != nil {
                reading.availability = .stale
            } else if reading.availability == .unavailable {
                reading.availability = .unknown
            }
            readings[component] = reading
        }
    }

    /// Desconexão: tudo que tinha valor vira desatualizado na hora.
    /// Incrementa a sessão para pacote atrasado ser descartado.
    mutating func endSession() {
        guard isConnected else { return }
        isConnected = false
        sessionID += 1
        for component in BatteryComponent.allCases {
            var reading = readings[component]!
            if reading.percent != nil {
                reading.availability = .stale
            }
            readings[component] = reading
        }
    }

    // MARK: - Ingestão de pacotes

    enum IngestResult: Equatable {
        case accepted(component: BatteryComponent, percent: Int)
        case rejected(component: BatteryComponent, reason: String)
        case notBattery
    }

    /// Aceitação estrita: vendor 000A, característica 1102, comando
    /// 8306/8307/8323, payload de 2 bytes [status, percentual].
    /// Status 00/01/02 é ignorado (o app oficial ignora o byte de
    /// status; 01/02 aparecem em variantes da família); outro
    /// status não é interpretado. Valor FF = desconhecido, nunca
    /// percentual; valor válido é 0–100, sessão atual. Qualquer
    /// rejeição preserva a leitura boa anterior; quem chama registra
    /// o bruto no log. Pacote mais velho que a última leitura
    /// (fora de ordem) também é rejeitado.
    mutating func ingest(command: UInt16, vendor: UInt16,
                         characteristicUUID: String,
                         expectedCharacteristicUUID: String,
                         payload: [UInt8], source: BatterySource,
                         sessionID packetSessionID: Int,
                         date: Date? = nil) -> IngestResult {
        guard let component = BatteryComponent.fromReplyCommand(command) else {
            return .notBattery
        }
        func reject(_ reason: String) -> IngestResult {
            .rejected(component: component, reason: reason)
        }
        guard isConnected, packetSessionID == sessionID else {
            return reject("sessão antiga ou desconectado")
        }
        guard vendor == Self.expectedVendor else {
            return reject("vendor \(String(format: "%04X", vendor)) inesperado")
        }
        guard characteristicUUID.uppercased() == expectedCharacteristicUUID.uppercased() else {
            return reject("característica inesperada")
        }
        guard payload.count == 2 else {
            return reject("payload de \(payload.count) bytes (esperado 2)")
        }
        guard payload[0] <= 0x02 else {
            return reject("status \(String(format: "%02X", payload[0])) não interpretado")
        }
        if payload[1] == 0xFF {
            return reject("valor FF = bateria desconhecida, não é percentual")
        }
        guard payload[1] <= 100 else {
            return reject("percentual \(payload[1]) fora de 0–100")
        }
        let now = date ?? clock()
        if let updated = readings[component]!.lastUpdated, now < updated {
            return reject("pacote fora de ordem (mais velho que a última leitura)")
        }
        readings[component] = BatteryReading(
            percent: Int(payload[1]), lastUpdated: now, source: source,
            availability: .confirmed, confidence: component.confidence,
            sessionID: sessionID)
        return .accepted(component: component, percent: Int(payload[1]))
    }

    /// Leitura que falhou (timeout/erro de escrita/payload inválido em
    /// resposta associada): sem leitura válida nesta sessão, o
    /// componente fica indisponível — nunca um número inventado.
    mutating func markReadFailed(_ component: BatteryComponent,
                                 sessionID packetSessionID: Int) {
        guard isConnected, packetSessionID == sessionID else { return }
        var reading = readings[component]!
        guard reading.sessionID != sessionID else { return }
        reading.availability = .unavailable
        readings[component] = reading
    }
}
