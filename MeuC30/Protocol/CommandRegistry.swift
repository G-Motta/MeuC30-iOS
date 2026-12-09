import Foundation

/// Registro de comandos conhecidos pelo código. Todos os comandos de
/// alteração estão BLOQUEADOS na v0.2: nenhum é enviado ao fone até haver
/// captura do app oficial + teste no C30 do usuário. As leituras (GET) só
/// são enviadas quando o usuário toca em "Executar leituras de diagnóstico".
struct CommandSpec: Identifiable {
    let id: String
    let name: String
    let getCommand: UInt16?
    let setCommand: UInt16?
    let payloadDescription: String
    let expectedReply: String
    let capturedReply: String
    let status: ValidationStatus
}

enum CommandRegistry {
    static let all: [CommandSpec] = [
        .init(id: "firmware", name: "Firmware", getCommand: 0x0309, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8309 + texto ASCII (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .hypothesis),
        .init(id: "battery-a", name: "Bateria (candidato A)", getCommand: 0x0306, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8306 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .hypothesis),
        .init(id: "battery-b", name: "Bateria (candidato B)", getCommand: 0x0307, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8307 + [status, valor] (hipótese)",
              capturedReply: "FF 04 00 02 00 0A 83 07 00 5A (valor 90; componente NÃO identificado)",
              status: .hypothesis),
        .init(id: "battery-c", name: "Bateria (candidato C)", getCommand: 0x0323, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8323 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .hypothesis),
        .init(id: "anc-mode", name: "Modo ANC/transparência", getCommand: 0x0310, setCommand: 0x0311,
              payloadDescription: "SET com 1 byte (valores não comprovados)",
              expectedReply: "8310 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "anc-level", name: "Nível/cena ANC", getCommand: 0x0324, setCommand: 0x0325,
              payloadDescription: "SET com 1 byte (valores não comprovados)",
              expectedReply: "8324 + pares (nível, ativo) (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "anc-env", name: "ANC adaptativo ao ambiente", getCommand: 0x0364, setCommand: 0x0365,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "8364 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "game", name: "Modo jogo", getCommand: 0x030E, setCommand: 0x030F,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "830E + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "multipoint", name: "Dois aparelhos", getCommand: 0x0314, setCommand: 0x0315,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "8314 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "touch", name: "Desativar toque", getCommand: 0x0312, setCommand: 0x0313,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "8312 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "movie", name: "Modo filme", getCommand: 0x0327, setCommand: 0x0328,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "8327 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "prompt-volume", name: "Volume dos avisos de voz", getCommand: 0x0319, setCommand: 0x0320,
              payloadDescription: "SET 0–100 (faixa não comprovada)",
              expectedReply: "8319 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "find-left", name: "Encontrar fone (candidato esquerdo)", getCommand: nil, setCommand: 0x033A,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "desconhecida",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "find-right", name: "Encontrar fone (candidato direito)", getCommand: nil, setCommand: 0x033B,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "desconhecida",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "eq", name: "Equalizador 9 bandas", getCommand: nil, setCommand: 0x0E02,
              payloadDescription: "vendor 001D, 1 frame/banda (não comprovado neste aparelho)",
              expectedReply: "desconhecida", capturedReply: "nenhuma neste aparelho", status: .blocked),
    ]

    /// Leituras que o diagnóstico pode enviar (somente leitura).
    static var diagnosticGets: [CommandSpec] { all.filter { $0.getCommand != nil } }
}
