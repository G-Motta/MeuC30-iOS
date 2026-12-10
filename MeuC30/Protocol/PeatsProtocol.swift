import Foundation

/// Estado de evidência de um recurso/comando. Nada vira "confirmado" só
/// porque existe no código: é preciso captura ou teste real no aparelho.
enum ValidationStatus: String {
    case confirmed = "Confirmado"
    case hypothesis = "Hipótese"
    case untested = "Não testado"
    case blocked = "Bloqueado"
}

/// Um pacote estruturado, com os bytes brutos preservados para diagnóstico.
struct PeatsPacket: Identifiable {
    let id = UUID()
    let date: Date
    let direction: String // "TX" ou "RX"
    let characteristicUUID: String
    let raw: [UInt8]
    let vendor: UInt16
    let command: UInt16
    let payload: [UInt8]

    var rawHex: String { PeatsProtocol.hex(raw) }
    var commandHex: String { String(format: "%04X", command) }
    var vendorHex: String { String(format: "%04X", vendor) }
}

enum ParserEvent {
    case packet(PeatsPacket)
    case unknown(bytes: [UInt8], reason: String)
}

/// Frame observado: FF 04 00 [comprimento] [vendor:2] [comando:2] [payload].
/// Desde a v0.4.0 o parser também aceita FF 03 00 na recepção
/// (variante documentada da mesma família de protocolo); o envio
/// continua FF 04, como validado neste aparelho. Bytes fora desses
/// formatos são preservados como desconhecidos no diagnóstico.
enum PeatsProtocol {
    static let maxBufferBytes = 512

    static func frame(vendor: UInt16 = 0x000A, command: UInt16, payload: [UInt8] = []) -> Data {
        precondition(payload.count <= 255)
        var bytes: [UInt8] = [0xFF, 0x04, 0x00, UInt8(payload.count)]
        bytes.append(UInt8(vendor >> 8)); bytes.append(UInt8(vendor & 0xFF))
        bytes.append(UInt8(command >> 8)); bytes.append(UInt8(command & 0xFF))
        bytes.append(contentsOf: payload)
        return Data(bytes)
    }

    static func hex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
    static func hex(_ data: Data) -> String { hex([UInt8](data)) }
}

/// Parser com buffer persistente entre notificações: lida com pacote
/// fragmentado, vários pacotes concatenados e cabeçalho inválido sem travar.
struct PacketParser {
    private(set) var buffer: [UInt8] = []

    mutating func reset() { buffer.removeAll() }

    mutating func append(_ bytes: [UInt8], characteristicUUID: String, date: Date = Date()) -> [ParserEvent] {
        buffer.append(contentsOf: bytes)
        var events: [ParserEvent] = []

        if buffer.count > PeatsProtocol.maxBufferBytes {
            events.append(.unknown(bytes: buffer, reason: "buffer excedeu \(PeatsProtocol.maxBufferBytes) bytes; descartado"))
            buffer.removeAll()
            return events
        }

        while !buffer.isEmpty {
            guard buffer[0] == 0xFF else {
                // Ressincroniza no próximo FF, preservando o lixo como desconhecido.
                if let next = buffer.firstIndex(of: 0xFF), next > 0 {
                    events.append(.unknown(bytes: Array(buffer[..<next]), reason: "bytes antes de um cabeçalho FF 03/04 00"))
                    buffer.removeFirst(next)
                    continue
                }
                events.append(.unknown(bytes: buffer, reason: "sem cabeçalho FF 03/04 00"))
                buffer.removeAll()
                break
            }
            // Valida os bytes fixos do cabeçalho assim que chegam, mesmo com
            // o pacote fragmentado: FF 03 00 ou FF 04 00.
            if buffer.count >= 2, buffer[1] != 0x04, buffer[1] != 0x03 {
                events.append(contentsOf: discardInvalidHeader(reason: "segundo byte do cabeçalho não é 03 nem 04"))
                continue
            }
            if buffer.count >= 3, buffer[2] != 0x00 {
                events.append(contentsOf: discardInvalidHeader(reason: "terceiro byte do cabeçalho não é 00"))
                continue
            }
            guard buffer.count >= 8 else { break } // cabeçalho parcial: espera o restante
            let length = Int(buffer[3])
            let total = 8 + length
            guard total <= PeatsProtocol.maxBufferBytes else {
                events.append(contentsOf: discardInvalidHeader(reason: "comprimento declarado excede o limite do buffer"))
                continue
            }
            guard buffer.count >= total else { break } // payload incompleto: espera o restante
            let raw = Array(buffer[..<total])
            buffer.removeFirst(total)
            let vendor = UInt16(raw[4]) << 8 | UInt16(raw[5])
            let command = UInt16(raw[6]) << 8 | UInt16(raw[7])
            events.append(.packet(PeatsPacket(
                date: date, direction: "RX", characteristicUUID: characteristicUUID,
                raw: raw, vendor: vendor, command: command, payload: Array(raw[8..<total])
            )))
            // Bytes além do payload declarado voltam ao loop: ou são o
            // próximo pacote concatenado, ou viram desconhecidos no log.
        }
        return events
    }

    /// Descarta um cabeçalho malformado preservando os bytes como
    /// desconhecidos e ressincronizando no próximo FF, se houver.
    private mutating func discardInvalidHeader(reason: String) -> [ParserEvent] {
        if let next = buffer.dropFirst().firstIndex(of: 0xFF) {
            let discarded = Array(buffer[..<next])
            buffer.removeFirst(next)
            return [.unknown(bytes: discarded, reason: "cabeçalho inválido: \(reason)")]
        }
        let discarded = buffer
        buffer.removeAll()
        return [.unknown(bytes: discarded, reason: "cabeçalho inválido: \(reason)")]
    }
}

/// Descrição redigida do manufacturer data do advertisement, só para
/// o log de diagnóstico (investigação futura de bateria pré-conexão).
///
/// Estrutura documentada na família (exemplo H3): company ID (2),
/// 'S' + código do firmware (2), três bytes candidatos a bateria
/// L/R/estojo, endereço Bluetooth clássico (6 bytes), 00 e a string
/// de versão. O endereço NUNCA é registrado: os bytes 7..<13 são
/// omitidos. Se o formato não casar (curto demais ou sem 'S' na
/// posição esperada), registra só comprimento + hash FNV-1a, sem
/// nenhum byte bruto — não dá para saber quais seriam o endereço.
enum AdvertisementLog {
    static func redactedManufacturerDescription(_ bytes: [UInt8]) -> String {
        let hash = fnv1aHex(bytes)
        guard bytes.count >= 13, bytes[2] == 0x53 else {
            return "manufacturer data: \(bytes.count) bytes, formato não reconhecido; só comprimento + hash \(hash) (bytes omitidos)"
        }
        let prefix = PeatsProtocol.hex(Array(bytes[..<7]))
        let suffixBytes = Array(bytes[13...])
        let suffix: String
        if suffixBytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7F }) {
            suffix = "\"" + String(bytes: suffixBytes, encoding: .ascii)! + "\""
        } else {
            suffix = PeatsProtocol.hex(suffixBytes)
        }
        return "manufacturer data: \(bytes.count) bytes, prefixo \(prefix) (company + código + 3 bytes candidatos a bateria), endereço omitido, sufixo \(suffix), hash \(hash)"
    }

    private static func fnv1aHex(_ bytes: [UInt8]) -> String {
        var hash: UInt32 = 0x811C_9DC5
        for byte in bytes {
            hash ^= UInt32(byte)
            hash = hash &* 0x0100_0193
        }
        return String(format: "%08X", hash)
    }
}
