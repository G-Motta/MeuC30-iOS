import Foundation

/// Modo de ruído do C30 — ÚNICO controle de alteração liberado na v0.2.5.
///
/// Evidência (hardware do usuário, firmware S22_20251209_v0.7.5,
/// diferencial via app oficial em 2026-12-10): GET 0310 responde
/// 00 00 = Normal, 00 01 = ANC, 00 02 = Transparência.
/// SET 0311 com payload de 1 byte é o comando documentado na pesquisa
/// aberta do protocolo (tabela de comandos registrada no projeto);
/// o frame segue o formato já observado nas leituras:
/// FF 04 00 [comprimento] [vendor 000A] [comando] [payload].
/// O SET foi validado neste aparelho na v0.2.5 (2026-12-10):
/// 0311=01 e 0311=02 confirmados pela releitura e pelo som do fone.
/// Quem confirma continua sendo a releitura, nunca a escrita em si.
enum ANCMode: UInt8, CaseIterable, Equatable {
    case normal = 0
    case anc = 1
    case transparency = 2

    var label: String {
        switch self {
        case .normal: return "Normal"
        case .anc: return "ANC"
        case .transparency: return "Transparência"
        }
    }

    /// Frame SET exato: FF 04 00 01 00 0A 03 11 <valor>.
    var setFrame: Data {
        PeatsProtocol.frame(command: 0x0311, payload: [rawValue])
    }

    /// Interpreta o payload [status, valor] da resposta 8310.
    /// Fora de 0/1/2 não interpreta: devolve nil (código bruto na UI).
    static func fromReplyPayload(_ payload: [UInt8]) -> ANCMode? {
        guard payload.count == 2 else { return nil }
        return ANCMode(rawValue: payload[1])
    }
}

/// Estado honesto de um envio de modo ANC. Só vira .confirmed quando a
/// releitura do GET 0310 mostra o valor alvo; sem ACK, mas com releitura
/// correta, também é confirmado. Nunca há reenvio automático.
enum ANCModeSendState: Equatable {
    case idle
    case sending(ANCMode)
    case awaitingConfirmation(ANCMode)
    case confirmed(ANCMode)
    case failed(ANCMode, String)

    var isInProgress: Bool {
        switch self {
        case .sending, .awaitingConfirmation: return true
        case .idle, .confirmed, .failed: return false
        }
    }

    var label: String? {
        switch self {
        case .idle: return nil
        case .sending(let mode): return "Enviando \(mode.label)…"
        case .awaitingConfirmation(let mode):
            return "Aguardando confirmação de \(mode.label) (relendo o fone)…"
        case .confirmed(let mode): return "\(mode.label) confirmado pela releitura do fone."
        case .failed(let mode, let reason):
            return "Falhou ao aplicar \(mode.label): \(reason). Nada foi reenviado."
        }
    }
}
