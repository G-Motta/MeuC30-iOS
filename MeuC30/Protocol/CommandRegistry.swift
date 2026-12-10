import Foundation

/// Registro de comandos conhecidos pelo código. v0.2.8: liberados
/// modo ANC (0311) e EQ (0E02), validados no hardware, e — por
/// autorização do usuário, com SET documentado + releitura —
/// desativar toque (0313), volume dos avisos (0320, faixa 0–100)
/// e cenas ANC (0325, código em 1 byte).
/// Removidos a pedido do usuário: encontrar fones, modo filme,
/// dois aparelhos (v0.3.2) e
/// modo jogo (só leitura 030E segue no diagnóstico). ANC adaptativo
/// liberado na v0.4.0 (SET 0365 documentado + diferencial neste
/// aparelho). Gestos/custom keys somente leitura (GET 03AA);
/// escrita 03AB não implementada.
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
        .init(id: "battery-a", name: "Left battery", getCommand: 0x0306, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8306 + [status, percentual]",
              capturedReply: "00 64 = 100% (esquerdo pela documentação aberta; ambos em 100%)", status: .hypothesis),
        .init(id: "battery-b", name: "Right battery", getCommand: 0x0307, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8307 + [status, percentual]",
              capturedReply: "00 64 = 100% (direito pela documentação aberta; ambos em 100%)",
              status: .hypothesis),
        .init(id: "battery-c", name: "Case battery", getCommand: 0x0323, setCommand: nil,
              payloadDescription: "GET sem payload", expectedReply: "8323 + [status, percentual]",
              capturedReply: "00 1E = 30%, igual ao app oficial (estojo confirmado)", status: .confirmed),
        .init(id: "anc-mode", name: "ANC mode", getCommand: 0x0310, setCommand: 0x0311,
              payloadDescription: "SET 0311 com 1 byte: 0 Normal, 1 ANC, 2 Transparência (validado neste aparelho na v0.2.5)",
              expectedReply: "8310 + [status, valor]; confirmação só pela releitura do GET 0310",
              capturedReply: "00 00 Normal, 00 01 ANC, 00 02 Transparência; SET 01/02 confirmado por releitura e som (2026-12-10)", status: .confirmed),
        .init(id: "anc-level", name: "ANC scene", getCommand: 0x0324, setCommand: 0x0325,
              payloadDescription: "SET 0325 com o código da cena em 1 byte (documentado); confirmação pela releitura 0324",
              expectedReply: "8324 + pares (código, ativo); 12 Indoor, 13 Outdoor, 14 Traffic, 11 Adaptive",
              capturedReply: "cenas 12/13/14 confirmadas por releitura; Adaptive oficial => 11 ativo (2026-12-10)", status: .untested),
        .init(id: "anc-env", name: "Adaptive ANC", getCommand: 0x0364, setCommand: 0x0365,
              payloadDescription: "SET 0365 documentado (0/1) na sequência da cena + releituras 0364/0324; diferencial oficial confirmado neste aparelho (2026-12-10), envio pelo Nothing X a testar",
              expectedReply: "8364 + [status, valor]",
              capturedReply: "00 00 desligado; 00 01 com Adaptive ligado no oficial", status: .untested),
        .init(id: "custom-keys", name: "Gestures (read-only)", getCommand: 0x03AA, setCommand: nil,
              payloadDescription: "somente leitura: pares (gesto, ação); escrita 03AB não implementada",
              expectedReply: "83AA + pares (gesto, ação), no S22 sem byte de status",
              capturedReply: "relatório S22 de mesmo firmware responde; neste aparelho a capturar", status: .untested),
        .init(id: "game", name: "Game mode (read-only)", getCommand: 0x030E, setCommand: nil,
              payloadDescription: "controle removido a pedido do usuário; só leitura no diagnóstico",
              expectedReply: "830E + [status, valor]",
              capturedReply: "00 00 nas capturas", status: .blocked),
        .init(id: "touch", name: "Disable touch", getCommand: 0x0312, setCommand: 0x0313,
              payloadDescription: "SET 0313 0/1 (documentado); confirmação pela releitura 0312",
              expectedReply: "8312 + [status, valor]; 1 = desativar toque ligado confirmado",
              capturedReply: "00 01 com Disable touch ON no app oficial", status: .untested),
        .init(id: "prompt-volume", name: "Prompt volume", getCommand: 0x0319, setCommand: 0x0320,
              payloadDescription: "SET 0320 na faixa documentada 0–100; confirmação pela releitura 0319",
              expectedReply: "8319 + [status, valor]",
              capturedReply: "00 2D = 45", status: .untested),
        .init(id: "eq", name: "9-band equalizer", getCommand: nil, setCommand: 0x0E02,
              payloadDescription: "vendor 001D, 1 frame/banda: [9, índice, master -4,5dB×60, Hz×3, (ganho do preset oficial+ajuste)×60, Q×4096] BE; 12 curvas oficiais S22 (v0.4.0); validado neste aparelho (v0.2.6)",
              expectedReply: "sem leitura de EQ conhecida; resposta espontânea é só registrada no log",
              capturedReply: "frames Classic da gravação oficial no S22; usuário ouviu o EQ funcionar", status: .confirmed),
    ]

    /// Leituras que o diagnóstico pode enviar (somente leitura).
    static var diagnosticGets: [CommandSpec] { all.filter { $0.getCommand != nil } }
}
