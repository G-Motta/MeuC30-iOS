import Foundation

/// Mapeamento SOMENTE LEITURA das respostas GET, a partir de evidência:
/// captura de diagnóstico no C30 do usuário (2026-12-09, 4 rodadas
/// idênticas) comparada com prints do app oficial minutos depois, e ordem
/// esquerdo/direito conforme documentação aberta do protocolo.
/// Nenhuma função aqui envia comando; os envios vivem em
/// Features/ANCMode.swift, EQApply.swift e Controls.swift.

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
            return "\(mode.label) (confirmed)"
        }
        return String(format: "Raw code %02X (meaning not confirmed)", payload[1])
    }

    /// 8312: valor 1 = desativar toque ligado, confirmado contra o app
    /// oficial. Valor 0 ainda não foi capturado neste aparelho.
    static func touchDisableLabel(payload: [UInt8]) -> String? {
        guard payload.count == 2 else { return nil }
        switch payload[1] {
        case 1: return "On (confirmed)"
        case 0: return "Value 0 (off not yet captured on this device)"
        default:
            return String(format: "Raw code %02X (meaning not confirmed)", payload[1])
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

    /// Listas de pares (cenas 8324, gestos 83AA): algumas variantes
    /// prefixam um byte de cabeçalho/status 00, deixando o payload
    /// ímpar; nesse caso o 00 inicial é descartado. Payload ímpar
    /// sem esse cabeçalho não é interpretado.
    static func pairListBytes(payload: [UInt8]) -> [UInt8]? {
        if payload.count % 2 == 1 {
            guard payload.first == 0x00 else { return nil }
            return Array(payload.dropFirst())
        }
        return payload
    }

    /// 8324: pares (código, ativo). Captura: 12 00 13 00 14 00 11 01 —
    /// códigos 12/13/14 inativos e 11 ativo.
    static func ancScenes(payload: [UInt8]) -> [ANCScene]? {
        guard let bytes = pairListBytes(payload: payload), !bytes.isEmpty else { return nil }
        return stride(from: 0, to: bytes.count, by: 2).map {
            ANCScene(code: bytes[$0], isActive: bytes[$0 + 1] != 0)
        }
    }

    /// Um gesto da resposta 83AA: código do gesto + código da ação.
    /// Rótulos conforme a tabela documentada do protocolo; código
    /// fora da tabela vira rótulo genérico honesto, sem código cru
    /// na UI normal.
    struct GestureMapping: Equatable, Identifiable {
        let gesture: UInt8
        let action: UInt8
        var id: UInt8 { gesture }

        var gestureLabel: String {
            switch gesture {
            case 1: return "Tap Left"
            case 2: return "Tap Right"
            case 3: return "Double tap Left"
            case 4: return "Double tap Right"
            case 5: return "Triple tap Left"
            case 6: return "Triple tap Right"
            case 7: return "Hold Left"
            case 8: return "Hold Right"
            default: return "Unknown gesture"
            }
        }

        var actionLabel: String {
            switch action {
            case 0: return "None"
            case 1: return "Volume up"
            case 2: return "Volume down"
            case 3: return "Play/Pause"
            case 4: return "Game mode"
            case 5: return "Previous track"
            case 6: return "Next track"
            case 7: return "ANC cycle"
            case 8: return "Voice assistant"
            default: return "Unknown action"
            }
        }
    }

    /// 83AA: pares (gesto, ação). No S22 responde sem byte de status
    /// (relatório de mesmo firmware); variante com cabeçalho 00 e
    /// payload ímpar também é aceita. Somente leitura: a escrita
    /// 03AB não é implementada.
    static func customKeys(payload: [UInt8]) -> [GestureMapping]? {
        guard let bytes = pairListBytes(payload: payload), !bytes.isEmpty else { return nil }
        return stride(from: 0, to: bytes.count, by: 2).map {
            GestureMapping(gesture: bytes[$0], action: bytes[$0 + 1])
        }
    }
}
