import Foundation

/// Política pura do pull-to-refresh (v0.6.2, testável sem
/// BLE/UI): puxar para baixo na página principal relê o estado
/// quando conectado e procura/reconecta quando desconectado.
/// Nenhum comando novo: a releitura usa os mesmos GETs
/// validados do polling/diagnóstico, pela fila existente.
enum PullRefreshAction: Equatable {
    /// Conectado (ready): reler bateria + estado dos controles.
    case reread
    /// Conexão/varredura já em andamento: só aguardar assentar.
    case waitBusy
    /// Desconectado com periférico conhecido: reconectar nele.
    /// O gesto explícito do usuário pode procurar mesmo após
    /// desconexão manual (diferente da reconexão automática).
    case reconnectKnown
    /// Desconectado sem periférico conhecido: procurar.
    case scan
}

enum PullRefreshPolicy {
    static func action(isReady: Bool,
                       isBusyConnectingOrScanning: Bool,
                       hasKnownPeripheral: Bool) -> PullRefreshAction {
        if isReady { return .reread }
        if isBusyConnectingOrScanning { return .waitBusy }
        return hasKnownPeripheral ? .reconnectKnown : .scan
    }
}
