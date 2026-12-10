import Combine
import Foundation

/// Estado local do app (não é estado do fone): EQ visual e preferências.
/// Separado do estado observado via Bluetooth, que vive no BLEManager.
final class AppState: ObservableObject {
    @Published var eqOffsets: [Double] {
        didSet { persistEQ() }
    }
    @Published var eqPresetName: String = "Personalizado"
    /// Há alterações locais desde o último preset/edição. Se a curva
    /// atual é a última enviada, a tela mostra isso pelo estado do
    /// BLEManager (eqSendState), não por esta flag.
    @Published var eqHasLocalChanges = false

    init() {
        if let data = UserDefaults.standard.data(forKey: "eqOffsets.v2"),
           let saved = try? JSONDecoder().decode([Double].self, from: data) {
            eqOffsets = EQModel.clamped(saved)
        } else {
            eqOffsets = Array(repeating: 0, count: EQModel.bands.count)
        }
    }

    func applyPresetLocally(name: String, offsets: [Double]) {
        eqPresetName = name
        eqOffsets = EQModel.clamped(offsets)
        eqHasLocalChanges = true
    }

    func resetEQLocally() {
        applyPresetLocally(name: "Classic", offsets: Array(repeating: 0, count: EQModel.bands.count))
    }

    func markEQEdited() {
        eqPresetName = "Personalizado"
        eqHasLocalChanges = true
    }

    private func persistEQ() {
        if let data = try? JSONEncoder().encode(eqOffsets) {
            UserDefaults.standard.set(data, forKey: "eqOffsets.v2")
        }
    }
}
