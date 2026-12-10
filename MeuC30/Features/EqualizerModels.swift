import Foundation

/// Bandas do EQ do C30 S22: frequências, Q e ganhos-base da curva
/// Classic conforme gravação do app oficial num S22 de mesmo firmware
/// (pesquisa aberta registrada no projeto). Os rótulos dos sliders
/// seguem as frequências Classic; a curva enviada pode ser a de um
/// preset oficial (frequência/Q/ganho próprios por banda, ver
/// EQPreset abaixo) mais o ajuste manual do usuário.
struct EQBand: Identifiable {
    let id: Int
    let hz: Int
    let q: Double
    let baseGainDB: Double
    var label: String {
        // Rótulos conforme o app oficial: 20, 160, 300, 800, 1.8K, 2.8K,
        // 5K, 8K, 16K. (O formato %.1g gerava "2e+01 k" para 16K.)
        guard hz >= 1000 else { return "\(hz)" }
        let khz = Double(hz) / 1000
        if khz == khz.rounded() { return "\(Int(khz))K" }
        return String(format: "%.1fK", khz)
    }

    /// Rótulo só para exibição, com unidade ("160 Hz", "1.8 kHz").
    /// `label` continua sem unidade (usado em testes e mensagens).
    var displayLabel: String {
        guard hz >= 1000 else { return "\(hz) Hz" }
        let khz = Double(hz) / 1000
        if khz == khz.rounded() { return "\(Int(khz)) kHz" }
        return String(format: "%.1f kHz", khz)
    }
}

/// Uma banda de uma curva oficial: frequência, Q e ganho absolutos.
/// Alguns presets movem frequência/Q (ex.: Bass boost começa em
/// 50 Hz com Q 1,0 em vez de 20 Hz/Q 1,5), por isso a curva é
/// completa, não um offset sobre a Classic.
struct EQCurveBand: Equatable {
    let hz: Int
    let q: Double
    let gainDB: Double
}

/// Preset oficial do S22 (curva completa de 9 bandas).
struct EQPreset: Identifiable, Equatable {
    let name: String
    let bands: [EQCurveBand]
    var id: String { name }
}

enum EQModel {
    static let bands: [EQBand] = [
        EQBand(id: 0, hz: 20, q: 1.5, baseGainDB: -10.0),
        EQBand(id: 1, hz: 160, q: 1.4, baseGainDB: -8.0),
        EQBand(id: 2, hz: 300, q: 0.8, baseGainDB: -5.0),
        EQBand(id: 3, hz: 800, q: 1.0, baseGainDB: -3.0),
        EQBand(id: 4, hz: 1800, q: 1.5, baseGainDB: 3.1),
        EQBand(id: 5, hz: 2800, q: 1.5, baseGainDB: 3.0),
        EQBand(id: 6, hz: 5000, q: 1.0, baseGainDB: -4.0),
        EQBand(id: 7, hz: 8000, q: 1.2, baseGainDB: 4.0),
        EQBand(id: 8, hz: 16000, q: 0.5, baseGainDB: 4.0),
    ]
    static let offsetRange: ClosedRange<Double> = -6...6

    /// As 12 curvas oficiais do S22 (fatos numéricos da gravação do
    /// app oficial num C30 S22, via pesquisa aberta do protocolo;
    /// implementação própria, nenhum código copiado). Substituem os
    /// presets locais aproximados das versões anteriores.
    /// Semântica dos sliders: o ajuste manual (-6...+6 dB, passo
    /// 0,5) é somado ao ganho da curva do preset selecionado;
    /// sliders em zero = preset oficial exato. Editar um slider
    /// mantém a curva do preset como base (frequência/Q/ganho) e
    /// só muda o ajuste somado.
    static let presets: [EQPreset] = [
        EQPreset(name: "Classic", bands: [EQCurveBand(hz: 20, q: 1.5, gainDB: -10.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -8.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -5.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -3.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 3.1), EQCurveBand(hz: 2800, q: 1.5, gainDB: 3.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -4.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 4.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 4.0)]),
        EQPreset(name: "Bass boost", bands: [EQCurveBand(hz: 50, q: 1.0, gainDB: 2.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -6.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -4.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -2.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 3.1), EQCurveBand(hz: 2800, q: 1.5, gainDB: 3.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -4.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 4.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 4.0)]),
        EQPreset(name: "Bass reduction", bands: [EQCurveBand(hz: 20, q: 0.9, gainDB: -13.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -11.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -6.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -4.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 3.1), EQCurveBand(hz: 2800, q: 1.5, gainDB: 3.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -4.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 4.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 4.0)]),
        EQPreset(name: "Treble enhancement", bands: [EQCurveBand(hz: 20, q: 1.5, gainDB: -10.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -8.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -5.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -3.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 3.1), EQCurveBand(hz: 2800, q: 1.5, gainDB: 4.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -1.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 6.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 5.0)]),
        EQPreset(name: "Electronic", bands: [EQCurveBand(hz: 50, q: 1.0, gainDB: 1.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -6.5), EQCurveBand(hz: 300, q: 0.8, gainDB: -4.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -3.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 4.0), EQCurveBand(hz: 2800, q: 1.5, gainDB: 5.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -3.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 5.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 4.0)]),
        EQPreset(name: "Popular", bands: [EQCurveBand(hz: 20, q: 1.0, gainDB: -12.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -6.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -3.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -2.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 3.0), EQCurveBand(hz: 2800, q: 1.5, gainDB: 3.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -2.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 4.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 4.0)]),
        EQPreset(name: "Classical Music", bands: [EQCurveBand(hz: 50, q: 0.9, gainDB: 3.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -6.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -3.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -3.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 1.0), EQCurveBand(hz: 2800, q: 1.5, gainDB: 2.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -5.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 3.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 3.0)]),
        EQPreset(name: "Rock&roll", bands: [EQCurveBand(hz: 50, q: 1.0, gainDB: 2.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -5.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -3.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -4.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 3.5), EQCurveBand(hz: 2800, q: 1.5, gainDB: 3.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -1.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 5.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 6.0)]),
        EQPreset(name: "Folk", bands: [EQCurveBand(hz: 20, q: 1.5, gainDB: -15.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -6.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -5.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -2.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 3.5), EQCurveBand(hz: 2800, q: 1.5, gainDB: 5.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -4.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 1.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 2.0)]),
        EQPreset(name: "Book Whisper", bands: [EQCurveBand(hz: 20, q: 0.5, gainDB: -18.0), EQCurveBand(hz: 160, q: 1.0, gainDB: -18.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -2.0), EQCurveBand(hz: 800, q: 1.0, gainDB: 2.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 1.0), EQCurveBand(hz: 2800, q: 1.5, gainDB: 2.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: 3.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 2.0), EQCurveBand(hz: 16000, q: 0.8, gainDB: -14.0)]),
        EQPreset(name: "HIFI", bands: [EQCurveBand(hz: 20, q: 2.0, gainDB: -5.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -8.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -7.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -1.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 4.5), EQCurveBand(hz: 2800, q: 1.5, gainDB: 4.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -3.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 4.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 5.5)]),
        EQPreset(name: "ACG", bands: [EQCurveBand(hz: 50, q: 0.9, gainDB: 2.0), EQCurveBand(hz: 160, q: 1.4, gainDB: -4.0), EQCurveBand(hz: 300, q: 0.8, gainDB: -5.0), EQCurveBand(hz: 800, q: 1.0, gainDB: -5.0), EQCurveBand(hz: 1800, q: 1.5, gainDB: 4.0), EQCurveBand(hz: 2800, q: 1.5, gainDB: 5.0), EQCurveBand(hz: 5000, q: 1.0, gainDB: -2.0), EQCurveBand(hz: 8000, q: 1.2, gainDB: 4.0), EQCurveBand(hz: 16000, q: 0.5, gainDB: 3.0)]),
    ]

    static func preset(named name: String) -> EQPreset {
        presets.first { $0.name == name } ?? presets[0]
    }

    /// Passo discreto do ajuste local: a bolinha encaixa de 0,5 em 0,5 dB.
    static let stepDB: Double = 0.5

    /// Quantiza para o passo de 0,5 dB dentro da faixa -6...+6.
    static func snapped(_ value: Double) -> Double {
        let clamped = min(offsetRange.upperBound, max(offsetRange.lowerBound, value))
        return (clamped / stepDB).rounded() * stepDB
    }

    /// Visible value, e.g. "+2.5 dB", "0.0 dB", "-3.0 dB".
    static func formattedDB(_ value: Double) -> String {
        let v = snapped(value)
        let sign = v > 0 ? "+" : (v < 0 ? "-" : "")
        let magnitude = String(format: "%.1f", abs(v))
        return "\(sign)\(magnitude) dB"
    }

    static func clamped(_ offsets: [Double]) -> [Double] {
        bands.indices.map { i in
            snapped(i < offsets.count ? offsets[i] : 0)
        }
    }
}
