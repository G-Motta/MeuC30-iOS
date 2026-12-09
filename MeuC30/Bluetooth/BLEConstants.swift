import CoreBluetooth
import Foundation

enum BLEConstants {
    /// Serviço onde 1101/1102 foram observados no scan.
    static let controlService = CBUUID(string: "00001100-D102-11E1-9B23-00025B00A5A5")
    /// Canal de escrita inicialmente identificado (Read, Write).
    static let writeCharacteristic = CBUUID(string: "00001101-D102-11E1-9B23-00025B00A5A5")
    /// Canal de notificações inicialmente identificado (Read, Notify).
    static let notifyCharacteristic = CBUUID(string: "00001102-D102-11E1-9B23-00025B00A5A5")
    /// Serviço desconhecido/protegido: nunca escrever, nunca assinar notify.
    static let protectedService = CBUUID(string: "FF12")

    static let scanTimeout: TimeInterval = 20
    static let connectTimeout: TimeInterval = 15
    static let writeTimeout: TimeInterval = 5
    static let replyTimeout: TimeInterval = 4
}

struct DiscoveredDevice: Identifiable {
    let id: UUID
    let name: String
    /// Por que este aparelho é candidato (transparência, sem afirmar modelo).
    let candidateReason: String
    let rssi: Int
    let peripheral: CBPeripheral
}

struct DiscoveredServiceInfo: Identifiable {
    let id: String
    let characteristics: [String]
}
