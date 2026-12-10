import Foundation

/// Faixas oficiais de cor da bateria (v0.5.0): verde 70–100,
/// amarelo 20–69, vermelho abaixo de 20. Sem percentual válido,
/// nenhuma faixa — nada é inventado.
enum BatteryLevelBand: Equatable {
    case green
    case yellow
    case red

    static func forPercent(_ percent: Int?) -> BatteryLevelBand? {
        guard let percent, (0...100).contains(percent) else { return nil }
        if percent >= 70 { return .green }
        if percent >= 20 { return .yellow }
        return .red
    }
}

/// Regras puras de visibilidade da interface (v0.5.0), testáveis
/// sem BLE: conteúdo do fone (hero, bateria, modelo C30) só com
/// conexão real confirmada (ready + notify); menu SCENE só com o
/// modo ANC selecionado. Mostrar/esconder nunca envia comando.
enum DisplayVisibility {
    static func showsConnectedContent(isReady: Bool) -> Bool { isReady }
    static func showsModel(isReady: Bool) -> Bool { isReady }
    static func showsBattery(isReady: Bool) -> Bool { isReady }
    static func showsScene(mode: ANCMode?) -> Bool { mode == .anc }
}
