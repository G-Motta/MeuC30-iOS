import Combine
import Foundation

/// Estado local do app (não é estado do fone): EQ visual e preferências.
/// Separado do estado observado via Bluetooth, que vive no BLEManager.
///
/// EQ (v0.4.0): `eqPresetName` é a curva oficial selecionada (base
/// completa frequência/Q/ganho) e `eqOffsets` é o ajuste manual
/// somado ao ganho de cada banda do preset. Sliders em zero = preset
/// exato; editar slider mantém o preset como base.
final class AppState: ObservableObject {
    @Published var eqOffsets: [Double] {
        didSet { persistEQ() }
    }
    @Published var eqPresetName: String = "Classic" {
        didSet { persistEQ() }
    }
    /// Há alterações locais desde o último preset/edição. Se a curva
    /// atual é a última enviada, a tela mostra isso pelo estado do
    /// BLEManager (eqSendState), não por esta flag.
    @Published var eqHasLocalChanges = false

    init() {
        let defaults = UserDefaults.standard
        if let name = defaults.string(forKey: "eqPresetName.v3"),
           EQModel.presets.contains(where: { $0.name == name }) {
            eqPresetName = name
        }
        if let data = defaults.data(forKey: "eqOffsets.v3"),
           let saved = try? JSONDecoder().decode([Double].self, from: data) {
            eqOffsets = EQModel.clamped(saved)
        } else if let data = defaults.data(forKey: "eqOffsets.v2"),
                  let saved = try? JSONDecoder().decode([Double].self, from: data) {
            // Migração: offsets antigos eram relativos à Classic.
            eqPresetName = "Classic"
            eqOffsets = EQModel.clamped(saved)
        } else {
            eqOffsets = Array(repeating: 0, count: EQModel.bands.count)
        }
    }

    /// Preset oficial cuja curva é a base atual.
    var eqPreset: EQPreset { EQModel.preset(named: eqPresetName) }

    /// Chip do preset aceso só quando a curva é o preset exato.
    func isPresetSelected(_ name: String) -> Bool {
        eqPresetName == name && eqOffsets.allSatisfy { $0 == 0 }
    }

    func applyPresetLocally(name: String) {
        eqPresetName = EQModel.preset(named: name).name
        eqOffsets = Array(repeating: 0, count: EQModel.bands.count)
        eqHasLocalChanges = true
    }

    func resetEQLocally() {
        applyPresetLocally(name: "Classic")
    }

    func markEQEdited() {
        // Mantém a curva do preset como base; só o ajuste muda.
        eqHasLocalChanges = true
    }

    private func persistEQ() {
        if let data = try? JSONEncoder().encode(eqOffsets) {
            UserDefaults.standard.set(data, forKey: "eqOffsets.v3")
        }
        UserDefaults.standard.set(eqPresetName, forKey: "eqPresetName.v3")
    }
}
