import Foundation

/// Valor bruto observado numa resposta. O significado (qual componente,
/// qual modo) continua hipótese até comparação com o app oficial.
struct ObservedValue {
    let command: UInt16
    let payload: [UInt8]
    let date: Date

    /// Último byte do payload, quando existe. Não é interpretado como
    /// porcentagem/modo sem validação.
    var lastByte: Int? { payload.last.map(Int.init) }
    var payloadHex: String { PeatsProtocol.hex(payload) }
}

/// Estado de uma ação de botão. Só vira .confirmed com resposta válida.
enum ActionState: Equatable {
    case blocked
    case available
    case sending
    case awaitingReply
    case confirmed
    case failed(String)
    case unsupported

    var label: String {
        switch self {
        case .blocked: return "Blocked — not validated"
        case .available: return "Available"
        case .sending: return "Sending…"
        case .awaitingReply: return "Awaiting confirmation…"
        case .confirmed: return "Confirmed by earbuds"
        case .failed(let reason): return "Failed: \(reason)"
        case .unsupported: return "Unsupported"
        }
    }
}

/// Resultado de uma leitura de diagnóstico.
enum ReadResult: Equatable {
    case notRun
    case pending
    case replied(payloadHex: String)
    case noReply
    case writeError(String)

    var label: String {
        switch self {
        case .notRun: return "Not run"
        case .pending: return "Awaiting reply…"
        case .replied(let hex): return "Replied: \(hex)"
        case .noReply: return "No reply (timeout)"
        case .writeError(let e): return "Write error: \(e)"
        }
    }
}
