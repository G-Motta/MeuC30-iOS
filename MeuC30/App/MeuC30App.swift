import SwiftUI

@main
struct MeuC30App: App {
    @StateObject private var ble = BLEManager()
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(ble)
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .tint(NColor.white)
        }
    }
}
