import Foundation

/// Registro de comandos conhecidos pelo código. v0.2.7: módulo de
/// bateria lê 0306/0307/0323 automaticamente (GETs validados).
/// Liberados o
/// modo ANC (SET 0311, validado no hardware na v0.2.5) e aplicar EQ
/// (0E02 vendor 001D, frames da gravação oficial no S22; envio ainda
/// não testado neste aparelho e sem leitura de confirmação). Modo
/// jogo: controle removido a pedido do usuário, só a leitura segue
/// no diagnóstico. Todos os outros comandos de alteração continuam
/// BLOQUEADOS, sem código de envio. As leituras (GET) só são
/// enviadas quando o usuário toca em "Executar leituras de
/// diagnóstico".
/// v0.2.4: significados de leitura confirmados pela captura de 2026-12-09
/// comparada com prints do app oficial; ordem esquerdo/direito conforme
/// documentação aberta, ainda não distinguida neste aparelho (ambos 100%).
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
              payloadDescription: "GET sem payload", expectedReply: "8309 + texto ASCII",
              capturedReply: "S22_20251209_v0.7.5 (4 rodadas idênticas)", status: .confirmed),
        .init(id: "battery-a", name: "Bateria esquerda (ordem a distinguir)", getCommand: 0x0306, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8306 + [status, percentual]",
              capturedReply: "00 64 = 100% (esquerdo pela documentação aberta; ambos em 100%)", status: .hypothesis),
        .init(id: "battery-b", name: "Bateria direita (ordem a distinguir)", getCommand: 0x0307, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8307 + [status, percentual]",
              capturedReply: "00 64 = 100% (direito pela documentação aberta; ambos em 100%)",
              status: .hypothesis),
        .init(id: "battery-c", name: "Bateria do estojo", getCommand: 0x0323, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8323 + [status, percentual]",
              capturedReply: "00 1E = 30%, igual ao app oficial (estojo confirmado)", status: .confirmed),
        .init(id: "anc-mode", name: "Modo ANC/transparência", getCommand: 0x0310, setCommand: 0x0311,
              payloadDescription: "SET 0311 com 1 byte: 0 Normal, 1 ANC, 2 Transparência (validado neste aparelho na v0.2.5)",
              expectedReply: "8310 + [status, valor]; confirmação só pela releitura do GET 0310",
              capturedReply: "00 00 Normal, 00 01 ANC, 00 02 Transparência; SET 01/02 confirmado por releitura e som (2026-12-10)", status: .confirmed),
        .init(id: "anc-level", name: "Nível/cena ANC", getCommand: 0x0324, setCommand: 0x0325,
              payloadDescription: "SET com 1 byte (valores não comprovados)",
              expectedReply: "8324 + pares (código bruto, ativo); nomes não inventados",
              capturedReply: "12 00 13 00 14 00 11 01 (código 11 ativo)", status: .blocked),
        .init(id: "anc-env", name: "ANC adaptativo ao ambiente", getCommand: 0x0364, setCommand: 0x0365,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "8364 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "game", name: "Modo jogo (somente leitura)", getCommand: 0x030E, setCommand: nil,
              payloadDescription: "controle removido a pedido do usuário; só leitura no diagnóstico",
              expectedReply: "830E + [status, valor]",
              capturedReply: "00 00 nas capturas", status: .blocked),
        .init(id: "multipoint", name: "Dois aparelhos", getCommand: 0x0314, setCommand: 0x0315,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "8314 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "touch", name: "Desativar toque", getCommand: 0x0312, setCommand: 0x0313,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "8312 + [status, valor]; 1 = desativar toque ligado confirmado",
              capturedReply: "00 01 com Disable touch ON no app oficial", status: .blocked),
        .init(id: "movie", name: "Modo filme", getCommand: 0x0327, setCommand: 0x0328,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "8327 + [status, valor] (hipótese)",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "prompt-volume", name: "Volume dos avisos de voz", getCommand: 0x0319, setCommand: 0x0320,
              payloadDescription: "SET 0–100 (faixa não comprovada)",
              expectedReply: "8319 + [status, valor]",
              capturedReply: "00 2D = 45 (valor não exibido no print oficial)", status: .blocked),
        .init(id: "find-left", name: "Encontrar fone (candidato esquerdo)", getCommand: nil, setCommand: 0x033A,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "desconhecida",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "find-right", name: "Encontrar fone (candidato direito)", getCommand: nil, setCommand: 0x033B,
              payloadDescription: "SET 0/1 (hipótese)", expectedReply: "desconhecida",
              capturedReply: "nenhuma neste aparelho", status: .blocked),
        .init(id: "eq", name: "Equalizador 9 bandas", getCommand: nil, setCommand: 0x0E02,
              payloadDescription: "vendor 001D, 1 frame/banda: [9, índice, master -4,5dB×60, Hz×3, (base+ajuste)×60, Q×4096] BE; liberado para teste, envio não testado neste aparelho",
              expectedReply: "sem leitura de EQ conhecida; resposta espontânea é só registrada no log",
              capturedReply: "frames Classic da gravação oficial no S22 (curva em zero reproduz byte a byte)", status: .untested),
    ]

    /// Leituras que o diagnóstico pode enviar (somente leitura).
    static var diagnosticGets: [CommandSpec] { all.filter { $0.getCommand != nil } }
}
