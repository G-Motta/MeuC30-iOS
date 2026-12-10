import Foundation

/// Controles liberados na v0.2.8 (autorização explícita do usuário):
/// desativar toque, dois aparelhos, volume dos avisos e cenas ANC.
/// Formatos da tabela de comandos registrada no projeto (pesquisa
/// aberta do protocolo, fatos apenas): SET de 1 byte, confirmação
/// somente pela releitura do GET correspondente, nunca pela escrita.
/// - Desativar toque: GET 0312 / SET 0313, 0 desligado, 1 ligado
///   (1 confirmado contra o app oficial neste aparelho).
/// - Dois aparelhos: GET 0314 / SET 0315, 0 desligado, 1 ligado.
/// - Volume dos avisos: GET 0319 / SET 0320, faixa 0–100
///   (leitura 45 capturada neste aparelho).
/// - Cenas ANC: GET 0324 (pares código/ativo) / SET 0325 com o
///   código da cena em 1 byte; nomes de cena não são inventados.
/// ANC adaptativo (0364) segue somente leitura: o SET não está
/// confirmado para este aparelho e não é inferido. Gestos/custom
/// keys não são liberados nesta versão.
enum ScalarControl {
    static func setFrame(command: UInt16, value: UInt8) -> Data {
        PeatsProtocol.frame(command: command, payload: [value])
    }

    static func touchDisableFrame(on: Bool) -> Data {
        setFrame(command: 0x0313, value: on ? 1 : 0)
    }

    static func multipointFrame(on: Bool) -> Data {
        setFrame(command: 0x0315, value: on ? 1 : 0)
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
