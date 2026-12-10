import SwiftUI
import WidgetKit

/// Widget de bateria do C30 (v0.6.0). Lê o retrato gravado
/// pelo app no App Group (BatteryShared). Nunca inventa valor:
/// sem retrato = indisponível; retrato velho mostra o horário
/// e o selo "Outdated". Cores por faixa oficial (verde 70–100,
/// amarelo 20–69, vermelho <20), identidade preto/branco.
@main
struct MeuC30WidgetBundle: WidgetBundle {
    var body: some Widget {
        BatteryWidget()
    }
}

struct BatteryEntry: TimelineEntry {
    let date: Date
    let snapshot: BatterySnapshot?
}

struct BatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteryEntry {
        BatteryEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context,
                     completion: @escaping (BatteryEntry) -> Void) {
        completion(BatteryEntry(date: Date(), snapshot: BatteryShared.load()))
    }

    func getTimeline(in context: Context,
                     completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        let now = Date()
        let entry = BatteryEntry(date: now, snapshot: BatteryShared.load())
        // O app recarrega as timelines a cada leitura nova; o
        // refresh periódico só garante o selo de desatualizado.
        let next = now.addingTimeInterval(15 * 60)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MeuC30BatteryWidget",
                            provider: BatteryProvider()) { entry in
            BatteryWidgetView(entry: entry)
        }
        .configurationDisplayName("C30 Battery")
        .description("Last known left, right and case battery from SoundPEATS+.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BatteryWidgetView: View {
    let entry: BatteryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let snapshot = entry.snapshot, snapshot.hasAnyValue {
                row(label: "LEFT", percent: snapshot.left)
                row(label: "RIGHT", percent: snapshot.right)
                row(label: "CASE", percent: snapshot.case_)
                footer(snapshot)
            } else {
                Spacer()
                Text("UNAVAILABLE")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .tracking(1.5)
                    .foregroundStyle(Color(white: 0.7))
                Text("Open SoundPEATS+ near your C30.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(white: 0.7))
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(Color.white)
        .widgetContainerBackground()
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("C30")
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .tracking(2)
            Circle()
                .fill(Color(red: 0.784, green: 0.063, blue: 0.180))
                .frame(width: 6, height: 6)
            Spacer()
        }
    }

    private func row(label: String, percent: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.5)
                .foregroundStyle(Color(white: 0.7))
                .frame(width: 44, alignment: .leading)
            bar(percent: percent)
            Text(percent.map { "\($0)%" } ?? "—")
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .frame(width: 52, alignment: .trailing)
        }
    }

    /// Barra contínua arredondada estilo Apple (v0.6.1),
    /// igual à do app. Sem dado válido: vazia.
    private func bar(percent: Int?) -> some View {
        let color: Color
        switch SharedBatteryBand.forPercent(percent) {
        case .green: color = Color(red: 0.133, green: 0.773, blue: 0.369)
        case .yellow: color = Color(red: 1, green: 0.780, blue: 0)
        case .red: color = Color(red: 0.784, green: 0.063, blue: 0.180)
        case nil: color = Color.clear
        }
        let fraction = BatteryBarFill.fraction(percent: percent)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                if fraction > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(geo.size.height,
                                          geo.size.width * fraction))
                }
            }
        }
        .frame(height: 8)
    }

    private func footer(_ snapshot: BatterySnapshot) -> some View {
        let stale = snapshot.isStale(now: entry.date)
        let time = snapshot.updatedAt.map {
            $0.formatted(date: .omitted, time: .shortened)
        } ?? "—"
        return Text(stale ? "Outdated · \(time)" : "Updated \(time)")
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(stale ? Color(red: 1, green: 0.780, blue: 0)
                                   : Color(white: 0.7))
    }
}

/// Fundo do widget (v0.6.1): adota a containerBackground API
/// no iOS 17+ (remove o aviso "Please adopt containerBackground
/// API" e usa as margens do sistema); no iOS 16 mantém o
/// fundo preto com padding próprio. Fundo preto do tema nos dois.
extension View {
    @ViewBuilder
    func widgetContainerBackground() -> some View {
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { Color.black }
        } else {
            padding(14).background(Color.black)
        }
    }
}
