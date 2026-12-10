import Foundation

/// Aplicar EQ ao fone — liberado para teste na v0.2.6 (escolha do usuário).
///
/// Evidência (pesquisa aberta registrada no projeto + gravação do app
/// oficial num C30 S22_20251209_v0.7.5, mesmo firmware):
/// - Comando `0E 02` no vendor `00 1D` para o S22 (NÃO `0E 01`, que é
///   das famílias Qualcomm/old-EQ). Um frame por banda, 9 bandas.
/// - Payload de 10 bytes: [contagem=9, índice 1-9,
///   master gain dB×60 s16 BE, frequência Hz×3 u16 BE,
///   ganho da banda dB×60 s16 BE, Q×4096 u16 BE truncado].
/// - Master gain do S22: -4,5 dB. Desde a v0.4.0 a curva enviada é a
///   do preset oficial selecionado (frequência/Q/ganho completos por
///   banda, EQModel.presets); o ajuste manual do usuário
///   (-6...+6 dB) é SOMADO ao ganho de cada banda do preset —
///   Classic com ajustes em zero reproduz byte a byte os frames
///   Classic da gravação oficial.
/// - EQ é somente escrita: não há leitura de EQ conhecida para
///   confirmar. Por isso o estado final é "enviado — sem confirmação
///   de leitura", nunca "confirmado". Respostas espontâneas, se
///   vierem, ficam registradas no log sem concluir nada.
/// O envio ainda NÃO foi testado neste aparelho: compilar não prova
/// que o fone aceita; a prova é o teste do usuário ouvindo a diferença.
enum EQApply {
    static let vendor: UInt16 = 0x001D
    static let command: UInt16 = 0x0E02
    static let masterGainDB: Double = -4.5

    private static func s16BE(_ value: Int) -> [UInt8] {
        let v = UInt16(bitPattern: Int16(clamping: value))
        return [UInt8(v >> 8), UInt8(v & 0xFF)]
    }

    private static func u16BE(_ value: Int) -> [UInt8] {
        let v = UInt16(clamping: value)
        return [UInt8(v >> 8), UInt8(v & 0xFF)]
    }

    /// Payload de uma banda da curva: ganho enviado = ganho do
    /// preset + ajuste manual.
    static func payload(curveBand: EQCurveBand, index: Int, offsetDB: Double) -> [UInt8] {
        let offset = EQModel.snapped(offsetDB)
        var bytes: [UInt8] = [UInt8(EQModel.bands.count), UInt8(index + 1)]
        bytes += s16BE(Int((masterGainDB * 60).rounded()))
        bytes += u16BE(curveBand.hz * 3)
        bytes += s16BE(Int(((curveBand.gainDB + offset) * 60).rounded()))
        // Q×4096 truncado, como nos frames da gravação (ex.: 0,8 -> 3276).
        bytes += u16BE(Int(curveBand.q * 4096))
        return bytes
    }

    static func frame(curveBand: EQCurveBand, index: Int, offsetDB: Double) -> Data {
        PeatsProtocol.frame(vendor: vendor, command: command,
                            payload: payload(curveBand: curveBand, index: index,
                                             offsetDB: offsetDB))
    }

    /// Os 9 frames da curva do preset + ajustes manuais.
    static func frames(preset: EQPreset, offsets: [Double]) -> [Data] {
        let clamped = EQModel.clamped(offsets)
        return preset.bands.enumerated().map { index, curveBand in
            frame(curveBand: curveBand, index: index, offsetDB: clamped[index])
        }
    }

    /// Compatibilidade: ajustes sobre a curva Classic.
    static func frames(offsets: [Double]) -> [Data] {
        frames(preset: EQModel.preset(named: "Classic"), offsets: offsets)
    }
}

/// Estado honesto de um envio de EQ. Sem leitura de EQ, o máximo que
/// se afirma é "enviado"; falha aponta a banda e para o restante,
/// sem reenvio automático.
enum EQSendState: Equatable {
    case idle
    case sending(bandIndex: Int, presetName: String, offsets: [Double])
    case sent(presetName: String, offsets: [Double])
    case failed(bandLabel: String, reason: String)

    var isInProgress: Bool {
        if case .sending = self { return true }
        return false
    }

    /// Ajustes da última curva enviada por completo, se houver.
    var sentOffsets: [Double]? {
        if case .sent(_, let offsets) = self { return offsets }
        return nil
    }

    /// Preset cuja curva foi enviada por completo, se houver.
    var sentPresetName: String? {
        if case .sent(let presetName, _) = self { return presetName }
        return nil
    }

    var label: String? {
        switch self {
        case .idle:
            return nil
        case .sending(let bandIndex, _, _):
            return "Enviando EQ… banda \(bandIndex + 1) de \(EQModel.bands.count)"
        case .sent:
            return "EQ enviado — sem confirmação de leitura; confira pelo som/app oficial."
        case .failed(let bandLabel, let reason):
            return "Falhou ao enviar a banda \(bandLabel): \(reason). Restante não enviado, nada foi reenviado."
        }
    }
}
