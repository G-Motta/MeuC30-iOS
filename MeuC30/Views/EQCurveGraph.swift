import SwiftUI

/// Gráfico da curva do EQ (v0.6.0), acima dos sliders: curva
/// suave pelos ganhos efetivos (preset + ajuste manual) de cada
/// banda, eixo de 0 dB destacado. Só visualização — arrastar
/// slider ou trocar preset não envia nada ao fone; o envio
/// continua no botão Apply (EQApply, sem alteração).
struct EQCurveGraph: View {
    let preset: EQPreset
    let offsets: [Double]

    private var gains: [Double] {
        EQCurveMath.effectiveGains(
            baseGains: preset.bands.map(\.gainDB), offsets: offsets)
    }

    var body: some View {
        Canvas { context, size in
            drawGrid(context: &context, size: size)
            drawCurve(context: &context, size: size)
        }
        .frame(height: 140)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let parts = zip(EQModel.bands, gains).map { band, gain in
            "\(band.displayLabel) \(String(format: "%.1f", gain)) dB"
        }
        return "Equalizer curve: " + parts.joined(separator: ", ")
    }

    /// X em escala logarítmica de frequência (20 Hz–16 kHz),
    /// como o ouvido percebe as bandas.
    private func point(index: Int, gain: Double, size: CGSize) -> CGPoint {
        let hz = Double(preset.bands[index].hz)
        let fraction = log2(hz / 20.0) / log2(16000.0 / 20.0)
        let x = 6 + CGFloat(min(max(fraction, 0), 1)) * (size.width - 12)
        let y = CGFloat(EQCurveMath.yFraction(gainDB: gain)) * (size.height - 12) + 6
        return CGPoint(x: x, y: y)
    }

    private func drawGrid(context: inout GraphicsContext, size: CGSize) {
        for db in [-12.0, -6.0, 0.0, 6.0, 12.0] {
            let y = CGFloat(EQCurveMath.yFraction(gainDB: db)) * (size.height - 12) + 6
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y))
            line.addLine(to: CGPoint(x: size.width, y: y))
            let isZero = db == 0
            context.stroke(
                line,
                with: .color(isZero ? NColor.white.opacity(0.55)
                                    : NColor.white.opacity(0.12)),
                lineWidth: isZero ? 1.5 : 1)
        }
    }

    private func drawCurve(context: inout GraphicsContext, size: CGSize) {
        let points = gains.indices.map { point(index: $0, gain: gains[$0], size: size) }
        guard points.count > 1 else { return }

        // Curva suave (Catmull-Rom convertido para Bézier cúbica).
        var path = Path()
        path.move(to: points[0])
        for i in 0..<(points.count - 1) {
            let p0 = points[max(i - 1, 0)]
            let p1 = points[i]
            let p2 = points[i + 1]
            let p3 = points[min(i + 2, points.count - 1)]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6,
                             y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6,
                             y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        context.stroke(path, with: .color(NColor.white), lineWidth: 2)

        for point in points {
            let dot = Path(ellipseIn: CGRect(
                x: point.x - 3.5, y: point.y - 3.5, width: 7, height: 7))
            context.fill(dot, with: .color(NColor.white))
        }
    }
}
