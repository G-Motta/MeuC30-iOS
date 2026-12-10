import Foundation

/// Registro de comandos conhecidos pelo código. v0.2.8: liberados
/// modo ANC (0311) e EQ (0E02), validados no hardware, e — por
/// autorização do usuário, com SET documentado + releitura —
/// desativar toque (0313), dois aparelhos (0315), volume dos
/// avisos (0320, faixa 0–100) e cenas ANC (0325, código em 1 byte).
/// Removidos a pedido do usuário: encontrar fones, modo filme e
/// modo jogo (só leitura 030E segue no diagnóstico). ANC adaptativo
/// (0364) somente leitura: SET não confirmado para este aparelho,
/// não inferido. Gestos/custom keys não liberados.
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
              payloadDescription: "SET 0325 com o código da cena em 1 byte (documentado); confirmação pela releitura 0324",
              expectedReply: "8324 + pares (código bruto, ativo); nomes não inventados",
              capturedReply: "12 00 13 00 14 00 11 01 (código 11 ativo)", status: .untested),
        .init(id: "anc-env", name: "ANC adaptativo ao ambiente (somente leitura)", getCommand: 0x0364, setCommand: nil,
              payloadDescription: "somente leitura: SET não confirmado para este aparelho, não inferido",
              expectedReply: "8364 + [status, valor]",
              capturedReply: "00 00 nas capturas", status: .blocked),
        .init(id: "game", name: "Modo jogo (somente leitura)", getCommand: 0x030E, setCommand: nil,
              payloadDescription: "controle removido a pedido do usuário; só leitura no diagnóstico",
              expectedReply: "830E + [status, valor]",
              capturedReply: "00 00 nas capturas", status: .blocked),
        .init(id: "multipoint", name: "Dois aparelhos", getCommand: 0x0314, setCommand: 0x0315,
              payloadDescription: "SET 0315 0/1 (documentado); pode desconectar/reconfigurar; confirmação pela releitura 0314",
              expectedReply: "8314 + [status, valor]",
              capturedReply: "00 00 nas capturas", status: .untested),
        .init(id: "touch", name: "Desativar toque", getCommand: 0x0312, setCommand: 0x0313,
              payloadDescription: "SET 0313 0/1 (documentado); confirmação pela releitura 0312",
              expectedReply: "8312 + [status, valor]; 1 = desativar toque ligado confirmado",
              capturedReply: "00 01 com Disable touch ON no app oficial", status: .untested),
        .init(id: "prompt-volume", name: "Volume dos avisos de voz", getCommand: 0x0319, setCommand: 0x0320,
              payloadDescription: "SET 0320 na faixa documentada 0–100; confirmação pela releitura 0319",
              expectedReply: "8319 + [status, valor]",
              capturedReply: "00 2D = 45", status: .untested),
        .init(id: "eq", name: "Equalizador 9 bandas", getCommand: nil, setCommand: 0x0E02,
              payloadDescription: "vendor 001D, 1 frame/banda: [9, índice, master -4,5dB×60, Hz×3, (base+ajuste)×60, Q×4096] BE; validado neste aparelho (v0.2.6)",
              expectedReply: "sem leitura de EQ conhecida; resposta espontânea é só registrada no log",
              capturedReply: "frames Classic da gravação oficial no S22; usuário ouviu o EQ funcionar", status: .confirmed),
    ]

    /// Leituras que o diagnóstico pode enviar (somente leitura).
    static var diagnosticGets: [CommandSpec] { all.filter { $0.getCommand != nil } }
}
