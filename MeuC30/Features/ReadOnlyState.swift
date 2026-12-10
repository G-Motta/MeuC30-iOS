import Foundation

/// Mapeamento SOMENTE LEITURA das respostas GET, a partir de evidência:
/// captura de diagnóstico no C30 do usuário (2026-12-09, 4 rodadas
/// idênticas) comparada com prints do app oficial minutos depois, e ordem
/// esquerdo/direito conforme documentação aberta do protocolo.
/// Nenhuma função aqui envia comando. Na v0.2.5 o único envio de
/// alteração é o modo ANC (Features/ANCMode.swift); todos os demais
/// controles seguem bloqueados e sem código de envio SET.
enum ReadOnlyState {
    /// 8309: texto ASCII do firmware, ex. "S22_20251209_v0.7.5" (confirmado).
    static func firmwareText(payload: [UInt8]) -> String? {
        guard !payload.isEmpty,
              payload.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) else { return nil }
        return String(bytes: payload, encoding: .ascii)
    }

    /// Payload [status, valor] com valor 0–100 (baterias 8306/8307/8323 e
    /// volume de avisos 8319). Fora dessa forma, não interpreta.
    static func percent(payload: [UInt8]) -> Int? {
        guard payload.count == 2, payload[1] <= 100 else { return nil }
        return Int(payload[1])
    }

    /// 8310: 0 = Normal, 1 = ANC, 2 = Transparência — os três
    /// confirmados por diferencial via app oficial neste aparelho
    /// (2026-12-10). Outros valores são código bruto, sem nome inventado.
    static func ancModeLabel(payload: [UInt8]) -> String? {
        guard payload.count == 2 else { return nil }
        if let mode = ANCMode(rawValue: payload[1]) {
            return "\(mode.label) (confirmado)"
        }
        return String(format: "Código bruto %02X (significado não confirmado)", payload[1])
    }

    /// 8312: valor 1 = desativar toque ligado, confirmado contra o app
    /// oficial. Valor 0 ainda não foi capturado neste aparelho.
    static func touchDisableLabel(payload: [UInt8]) -> String? {
        guard payload.count == 2 else { return nil }
        switch payload[1] {
        case 1: return "Ligado (confirmado)"
        case 0: return "Valor 0 (desligado ainda não capturado neste aparelho)"
        default:
            return String(format: "Código bruto %02X (significado não confirmado)", payload[1])
        }
    }

    /// Uma cena da resposta 8324: código bruto + flag de ativa.
    /// Nomes de cena NÃO são inventados.
    struct ANCScene: Equatable, Identifiable {
        let code: UInt8
        let isActive: Bool
        var id: UInt8 { code }
        var codeHex: String { String(format: "%02X", code) }
    }

    /// 8324: pares (código, ativo). Captura: 12 00 13 00 14 00 11 01 —
    /// códigos 12/13/14 inativos e 11 ativo. Payload ímpar não interpreta.
    static func ancScenes(payload: [UInt8]) -> [ANCScene]? {
        guard !payload.isEmpty, payload.count % 2 == 0 else { return nil }
        return stride(from: 0, to: payload.count, by: 2).map {
            ANCScene(code: payload[$0], isActive: payload[$0 + 1] != 0)
        }
    }
}
