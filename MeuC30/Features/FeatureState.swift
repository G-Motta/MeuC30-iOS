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
        case .blocked: return "Bloqueado — não validado"
        case .available: return "Disponível"
        case .sending: return "Enviando…"
        case .awaitingReply: return "Aguardando confirmação…"
        case .confirmed: return "Confirmado pelo fone"
        case .failed(let reason): return "Falhou: \(reason)"
        case .unsupported: return "Não suportado"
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
        case .notRun: return "Não executada"
        case .pending: return "Aguardando resposta…"
        case .replied(let hex): return "Respondeu: \(hex)"
        case .noReply: return "Sem resposta (timeout)"
        case .writeError(let e): return "Erro de escrita: \(e)"
        }
    }
}
