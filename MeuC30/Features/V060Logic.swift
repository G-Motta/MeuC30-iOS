import Foundation

/// Lógica pura da v0.6.0 (testável sem BLE/UI): alerta de
/// bateria baixa com rearme, ganhos efetivos do EQ para o
/// gráfico e política de reconexão automática.

/// Alerta de bateria baixa: notifica uma vez por componente
/// quando cai abaixo de 20%; só rearma (pode notificar de novo)
/// depois de voltar acima de 25%. Sem leitura válida, nada muda.
struct LowBatteryAlertState: Equatable {
    static let lowThreshold = 20
    static let rearmThreshold = 25

    /// Componentes já notificados e ainda não rearmados.
    private(set) var notified: Set<String> = []

    init(notified: Set<String> = []) {
        self.notified = notified
    }

    /// Devolve true se deve notificar agora para este componente.
    mutating func evaluate(component: String, percent: Int?) -> Bool {
        guard let percent, (0...100).contains(percent) else { return false }
        if percent > Self.rearmThreshold {
            notified.remove(component)
            return false
        }
        guard percent < Self.lowThreshold,
              !notified.contains(component) else { return false }
        notified.insert(component)
        return true
    }
}

/// Ganhos efetivos exibidos no gráfico do EQ: ganho da curva do
/// preset somado ao ajuste manual de cada banda. Só visualização;
/// o envio continua sendo EQApply, sem alteração.
enum EQCurveMath {
    /// Faixa vertical do gráfico (presets vão de -18 a +6 dB,
    /// ajuste manual soma até ±6 dB).
    static let displayRange: ClosedRange<Double> = -18...12

    static func effectiveGains(baseGains: [Double],
                               offsets: [Double]) -> [Double] {
        baseGains.indices.map { i in
            baseGains[i] + (i < offsets.count ? offsets[i] : 0)
        }
    }

    /// Posição vertical normalizada (0 = topo da faixa, 1 = base),
    /// com clamp para ganhos fora da faixa de exibição.
    static func yFraction(gainDB: Double) -> Double {
        let clamped = min(displayRange.upperBound,
                          max(displayRange.lowerBound, gainDB))
        let span = displayRange.upperBound - displayRange.lowerBound
        return (displayRange.upperBound - clamped) / span
    }
}

/// Política de reconexão automática (v0.6.0): ao abrir o app ou
/// voltar ao primeiro plano, reconecta sozinho somente se já
/// houve conexão anterior (periférico conhecido), o usuário não
/// desconectou manualmente nesta sessão do app e não há
/// conexão/varredura em andamento. Desconexão manual só é
/// respeitada até reabrir o app ou tocar em conectar/procurar.
enum AutoReconnectPolicy {
    static func shouldAttempt(hasKnownPeripheral: Bool,
                              userDisconnectedManually: Bool,
                              isReady: Bool,
                              isBusyConnectingOrScanning: Bool,
                              alreadyAttemptedThisForeground: Bool) -> Bool {
        hasKnownPeripheral
            && !userDisconnectedManually
            && !isReady
            && !isBusyConnectingOrScanning
            && !alreadyAttemptedThisForeground
    }
}
