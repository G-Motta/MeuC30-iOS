import Combine
import Foundation

struct LogEntry: Identifiable {
    let id = UUID()
    let date: Date
    let direction: String // TX, RX, INFO, ERRO
    let characteristicUUID: String?
    let message: String

    var formatted: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        let uuid = characteristicUUID.map { " [\($0)]" } ?? ""
        return "[\(f.string(from: date))] \(direction)\(uuid) \(message)"
    }
}

/// Log local de diagnóstico. Sem dados pessoais: só estados BLE, UUIDs de
/// serviços/características e bytes dos pacotes.
final class ProtocolLogger: ObservableObject {
    @Published private(set) var entries: [LogEntry] = []
    private let limit = 1000

    func log(_ direction: String, _ message: String, characteristicUUID: String? = nil) {
        entries.append(LogEntry(date: Date(), direction: direction,
                                characteristicUUID: characteristicUUID, message: message))
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
    }

    func clear() { entries.removeAll() }

    var exportText: String {
        (["Meu C30 — diagnóstico", "Exportado em \(Date())", ""] + entries.map(\.formatted))
            .joined(separator: "\n")
    }
}
