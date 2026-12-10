import Foundation
import UIKit
import UserNotifications

/// Notificação local de bateria baixa (v0.6.0): abaixo de 20%
/// em qualquer componente, uma vez por componente até voltar
/// acima de 25% (LowBatteryAlertState). A permissão só é pedida
/// no momento em que um alerta realmente aconteceria — nunca
/// na abertura do app. Sem leitura válida, nada é notificado.
final class LowBatteryNotifier {
    static let shared = LowBatteryNotifier()

    private let defaultsKey = "lowBatteryNotified.v1"
    private var state: LowBatteryAlertState

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        state = LowBatteryAlertState(notified: Set(saved))
    }

    /// Chamado a cada leitura de bateria aceita pelo BLEManager.
    func evaluate(component: BatteryComponent, percent: Int) {
        guard state.evaluate(component: component.label, percent: percent) else {
            persist()
            return
        }
        persist()
        post(component: component, percent: percent)
    }

    private func persist() {
        UserDefaults.standard.set(Array(state.notified), forKey: defaultsKey)
    }

    private func post(component: BatteryComponent, percent: Int) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                Self.deliver(component: component, percent: percent)
            case .notDetermined:
                // Pedido contextual: só quando há bateria baixa real.
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted {
                        Self.deliver(component: component, percent: percent)
                    }
                }
            case .denied:
                break
            @unknown default:
                break
            }
        }
    }

    private static func deliver(component: BatteryComponent, percent: Int) {
        let content = UNMutableNotificationContent()
        content.title = "C30 battery low"
        content.body = "\(component.label) battery is at \(percent)%."
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "low-battery-\(component.label.lowercased())",
            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Haptics refinados (v0.6.0): sucesso ao confirmar modo/cena
/// (e demais controles) pela releitura; o leve dos sliders do
/// EQ continua UISelectionFeedbackGenerator na HomeView.
enum Haptics {
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
