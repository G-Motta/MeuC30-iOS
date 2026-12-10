import Foundation

/// Controles liberados na v0.2.8 (autorização explícita do usuário):
/// desativar toque, volume dos avisos e cenas ANC. Dois aparelhos
/// (multipoint) removido na v0.3.2 a pedido do usuário.
/// Formatos da tabela de comandos registrada no projeto (pesquisa
/// aberta do protocolo, fatos apenas): SET de 1 byte, confirmação
/// somente pela releitura do GET correspondente, nunca pela escrita.
/// - Desativar toque: GET 0312 / SET 0313, 0 desligado, 1 ligado
///   (1 confirmado contra o app oficial neste aparelho).
/// - Volume dos avisos: GET 0319 / SET 0320, faixa 0–100
///   (leitura 45 capturada neste aparelho).
/// - Cenas ANC: GET 0324 (pares código/ativo) / SET 0325 com o
///   código da cena em 1 byte (12 Indoor, 13 Outdoor, 14 Traffic,
///   11 Adaptive no S22).
/// - ANC adaptativo: GET 0364 / SET 0365 documentado, 0 desligado,
///   1 ligado. Diferencial confirmado neste aparelho (2026-12-10):
///   ligar Adaptive no app oficial => cena 11 ativa + 8364=00 01.
///   Sequência ao tocar numa cena (v0.4.0): SET 0365 com 1 para
///   Adaptive / 0 para Indoor/Outdoor/Traffic, depois SET 0325 da
///   cena, depois releitura 0364 e 0324. Gestos/custom keys são
///   somente leitura (GET 03AA); escrita 03AB não implementada.
enum ScalarControl {
    static func setFrame(command: UInt16, value: UInt8) -> Data {
        PeatsProtocol.frame(command: command, payload: [value])
    }

    static func touchDisableFrame(on: Bool) -> Data {
        setFrame(command: 0x0313, value: on ? 1 : 0)
    }

    static let promptVolumeRange = 0...100

    static func clampedPromptVolume(_ value: Int) -> Int {
        min(max(value, promptVolumeRange.lowerBound), promptVolumeRange.upperBound)
    }

    static func promptVolumeFrame(_ value: Int) -> Data {
        setFrame(command: 0x0320, value: UInt8(clampedPromptVolume(value)))
    }

    static func ancSceneFrame(code: UInt8) -> Data {
        setFrame(command: 0x0325, value: code)
    }

    /// Código da cena Adaptive no S22.
    static let adaptiveSceneCode: UInt8 = 0x11

    static func adaptiveFrame(on: Bool) -> Data {
        setFrame(command: 0x0365, value: on ? 1 : 0)
    }

    /// Releitura escalar [status, valor] confirma só se o valor é o alvo.
    static func scalarConfirmed(payload: [UInt8], target: UInt8) -> Bool {
        payload.count == 2 && payload[1] == target
    }

    /// Releitura 8324 confirma só se o código alvo é a cena ativa.
    static func sceneConfirmed(payload: [UInt8], targetCode: UInt8) -> Bool {
        guard let scenes = ReadOnlyState.ancScenes(payload: payload) else { return false }
        return scenes.contains { $0.code == targetCode && $0.isActive }
    }
}

/// Estado honesto de um envio de controle. Só vira .confirmed quando
/// a releitura mostra o valor alvo. Nunca há reenvio automático.
enum ControlSendState: Equatable {
    case idle
    case sending(String)
    case awaitingConfirmation(String)
    case confirmed(String)
    case failed(String, String)

    var isInProgress: Bool {
        switch self {
        case .sending, .awaitingConfirmation: return true
        case .idle, .confirmed, .failed: return false
        }
    }

    var targetLabel: String? {
        switch self {
        case .idle: return nil
        case .sending(let label), .awaitingConfirmation(let label),
             .confirmed(let label), .failed(let label, _):
            return label
        }
    }

    var label: String? {
        switch self {
        case .idle: return nil
        case .sending(let target): return "Enviando \(target)…"
        case .awaitingConfirmation(let target):
            return "Aguardando confirmação de \(target) (relendo o fone)…"
        case .confirmed(let target): return "\(target) confirmado pela releitura do fone."
        case .failed(let target, let reason):
            return "Falhou ao aplicar \(target): \(reason). Nada foi reenviado."
        }
    }
}
