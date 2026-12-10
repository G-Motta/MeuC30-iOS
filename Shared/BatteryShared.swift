import Foundation

/// Código compartilhado entre o app e a extensão de widget
/// (v0.6.0). Sem SwiftUI/CoreBluetooth: só o retrato da bateria
/// gravado pelo app no App Group e lido pelo widget.
///
/// Honestidade: o widget nunca inventa valor. Sem retrato =
/// indisponível; retrato velho mostra o horário e é marcado
/// como desatualizado (staleAfter). Percentual fora de 0–100
/// é tratado como ausência de dado.
enum BatteryShared {
    static let appGroupID = "group.com.gabriel.meuc30"
    static let snapshotKey = "batterySnapshot.v1"
    /// Depois disto o retrato é exibido como desatualizado.
    static let staleAfter: TimeInterval = 15 * 60

    static var defaults: UserDefaults? {
        UserDefaults(suiteName: appGroupID)
    }

    static func save(_ snapshot: BatterySnapshot) {
        guard let defaults,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
    }

    static func load() -> BatterySnapshot? {
        guard let defaults,
              let data = defaults.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(BatterySnapshot.self, from: data)
    }
}

/// Faixas oficiais de cor (mesmas do app): verde 70–100,
/// amarelo 20–69, vermelho abaixo de 20.
enum SharedBatteryBand: Equatable {
    case green
    case yellow
    case red

    static func forPercent(_ percent: Int?) -> SharedBatteryBand? {
        guard let percent, (0...100).contains(percent) else { return nil }
        if percent >= 70 { return .green }
        if percent >= 20 { return .yellow }
        return .red
    }
}

/// Fração de preenchimento da barra contínua de bateria
/// (v0.6.1, estilo Apple): percentual válido vira 0–1;
/// sem dado válido, 0 (barra vazia, nada inventado).
enum BatteryBarFill {
    static func fraction(percent: Int?) -> Double {
        guard let percent, (0...100).contains(percent) else { return 0 }
        return Double(percent) / 100.0
    }
}

/// Último estado válido conhecido pelo app. Componente sem
/// leitura válida nesta sessão vai como nil (indisponível),
/// nunca com valor de sessão antiga fingindo ser atual.
struct BatterySnapshot: Codable, Equatable {
    var leftPercent: Int?
    var rightPercent: Int?
    var casePercent: Int?
    var updatedAt: Date?

    init(leftPercent: Int?, rightPercent: Int?,
         casePercent: Int?, updatedAt: Date?) {
        self.leftPercent = Self.valid(leftPercent)
        self.rightPercent = Self.valid(rightPercent)
        self.casePercent = Self.valid(casePercent)
        self.updatedAt = updatedAt
    }

    private static func valid(_ percent: Int?) -> Int? {
        guard let percent, (0...100).contains(percent) else { return nil }
        return percent
    }

    /// Valores saneados mesmo se o JSON gravado estiver fora da faixa.
    var left: Int? { Self.valid(leftPercent) }
    var right: Int? { Self.valid(rightPercent) }
    var case_: Int? { Self.valid(casePercent) }

    var hasAnyValue: Bool { left != nil || right != nil || case_ != nil }

    /// Desatualizado: sem horário ou horário mais velho que o limite.
    func isStale(now: Date) -> Bool {
        guard let updatedAt else { return true }
        return now.timeIntervalSince(updatedAt) > BatteryShared.staleAfter
    }
}
