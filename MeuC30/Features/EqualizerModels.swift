import Foundation

/// Bandas do EQ do C30 S22: frequências, Q e ganhos-base da curva
/// Classic conforme gravação do app oficial num S22 de mesmo firmware
/// (pesquisa aberta registrada no projeto). O ajuste do usuário é
/// somado ao ganho-base ao aplicar (ver EQApply.swift); o envio ainda
/// não foi testado neste aparelho.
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

    /// Presets locais de ajuste (somados à base Classic ao aplicar);
    /// não são os presets oficiais do app da SOUNDPEATS.
    static let presets: [(name: String, offsets: [Double])] = [
        ("Classic", [0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("Graves", [4, 3, 2, 0, 0, 0, 0, 0, 0]),
        ("Voz", [-2, -1, 0, 2, 3, 2, 0, 0, -1]),
        ("Agudos", [0, 0, 0, 0, 0, 1, 2, 3, 2]),
    ]

    /// Passo discreto do ajuste local: a bolinha encaixa de 0,5 em 0,5 dB.
    static let stepDB: Double = 0.5

    /// Quantiza para o passo de 0,5 dB dentro da faixa -6...+6.
    static func snapped(_ value: Double) -> Double {
        let clamped = min(offsetRange.upperBound, max(offsetRange.lowerBound, value))
        return (clamped / stepDB).rounded() * stepDB
    }

    /// Valor visível em pt-BR, ex.: "+2,5 dB", "0,0 dB", "-3,0 dB".
    static func formattedDB(_ value: Double) -> String {
        let v = snapped(value)
        let sign = v > 0 ? "+" : (v < 0 ? "-" : "")
        let magnitude = String(format: "%.1f", abs(v)).replacingOccurrences(of: ".", with: ",")
        return "\(sign)\(magnitude) dB"
    }

    static func clamped(_ offsets: [Double]) -> [Double] {
        bands.indices.map { i in
            snapped(i < offsets.count ? offsets[i] : 0)
        }
    }
}
