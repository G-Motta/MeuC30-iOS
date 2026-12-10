import Foundation

/// Fila serial de consultas de diagnóstico, como máquina de estados pura
/// (testável sem hardware).
///
/// Fases de um item: na fila → escrevendo → aguardando resposta → concluído.
/// Confirmação de escrita do CoreBluetooth NÃO é confirmação de execução
/// pelo fone: o prazo de resposta só começa depois da escrita confirmada, e
/// a consulta só conclui com resposta correspondente ou timeout.
///
/// Proteção de callbacks: cada item tem id interno; o callback de escrita só
/// conclui o item se a fase for "escrevendo" e a característica conferir.
/// Callback atrasado dentro da MESMA conexão é contado e ignorado. Ao
/// reconectar, `beginNewSession()` zera essa contagem: um callback da
/// conexão anterior que nunca chegou não pode fazer a fila ignorar a
/// confirmação legítima da nova conexão.
struct DiagnosticQueue {
    struct Item: Equatable {
        let id: UUID
        let specID: String
        let getCommand: UInt16
        let data: Data
        /// false para envios sem ACK esperado (SET de modo ANC e frames
        /// de EQ): a escrita confirmada conclui o item. No ANC a
        /// confirmação real vem da releitura GET seguinte; no EQ não
        /// há leitura, então nada é dado como confirmado. Leituras: true.
        var expectsReply: Bool = true
        /// Comando de resposta esperado (GET com bit alto: 03xx -> 83xx).
        var expectedReply: UInt16 { getCommand | 0x8000 }
        /// Vendor esperado na resposta (o mesmo usado no frame de consulta).
        var expectedVendor: UInt16 { 0x000A }
    }

    enum Phase: Equatable {
        case idle
        case writing(itemID: UUID)
        case awaitingReply(itemID: UUID)
    }

    enum WriteCallbackResult: Equatable {
        case accepted(item: Item)
        case failed(item: Item, message: String)
        case ignoredStale
        case ignoredWrongCharacteristic
        case ignoredNoPendingWrite
    }

    private(set) var pending: [Item] = []
    private(set) var current: Item?
    private(set) var phase: Phase = .idle
    private(set) var expectedStaleCallbacks = 0

    var isIdle: Bool { current == nil && pending.isEmpty }

    mutating func enqueue(_ item: Item) { pending.append(item) }

    mutating func startNext() -> Item? {
        guard current == nil, !pending.isEmpty else { return nil }
        let item = pending.removeFirst()
        current = item
        phase = .writing(itemID: item.id)
        return item
    }

    mutating func handleWriteCallback(characteristicUUID: String,
                                      expectedCharacteristicUUID: String,
                                      errorMessage: String?) -> WriteCallbackResult {
        guard characteristicUUID == expectedCharacteristicUUID else {
            return .ignoredWrongCharacteristic
        }
        if expectedStaleCallbacks > 0 {
            expectedStaleCallbacks -= 1
            return .ignoredStale
        }
        guard let item = current, phase == .writing(itemID: item.id) else {
            return .ignoredNoPendingWrite
        }
        if let errorMessage {
            current = nil
            phase = .idle
            return .failed(item: item, message: errorMessage)
        }
        if !item.expectsReply {
            // SET sem ACK esperado: escrita confirmada encerra o item.
            // Isso NÃO confirma execução; quem confirma é a releitura.
            current = nil
            phase = .idle
            return .accepted(item: item)
        }
        phase = .awaitingReply(itemID: item.id)
        return .accepted(item: item)
    }

    /// Timeout da escrita: encerra o item e marca que um callback atrasado
    /// ainda pode chegar (será ignorado, não concluirá o próximo item).
    mutating func writeTimedOut() -> Item? {
        guard let item = current, phase == .writing(itemID: item.id) else { return nil }
        current = nil
        phase = .idle
        expectedStaleCallbacks += 1
        return item
    }

    /// Resposta recebida: só conclui se aguardando e se comando, vendor e
    /// característica de origem conferirem com o esperado.
    mutating func handleReply(command: UInt16, vendor: UInt16,
                              characteristicUUID: String,
                              expectedCharacteristicUUID: String) -> Item? {
        guard characteristicUUID.uppercased() == expectedCharacteristicUUID.uppercased(),
              let item = current, phase == .awaitingReply(itemID: item.id),
              vendor == item.expectedVendor,
              command == item.expectedReply else { return nil }
        current = nil
        phase = .idle
        return item
    }

    /// Timeout de resposta (contado só após a escrita confirmada).
    mutating func replyTimedOut() -> Item? {
        guard let item = current, phase == .awaitingReply(itemID: item.id) else { return nil }
        current = nil
        phase = .idle
        return item
    }

    /// Cancela tudo. Se o motivo é desconexão, NÃO espera callback atrasado:
    /// ele pertence à conexão que acabou e não deve contaminar a próxima.
    /// Cancelamento mantendo a conexão continua contando o callback atrasado.
    mutating func cancelAll(disconnected: Bool = false) {
        if !disconnected, let item = current, phase == .writing(itemID: item.id) {
            expectedStaleCallbacks += 1
        }
        pending.removeAll()
        current = nil
        phase = .idle
    }

    /// Nova conexão = nova sessão: limpa qualquer expectativa de callback
    /// atrasado da conexão anterior, para a confirmação legítima do primeiro
    /// comando após reconectar nunca ser ignorada.
    mutating func beginNewSession() {
        pending.removeAll()
        current = nil
        phase = .idle
        expectedStaleCallbacks = 0
    }
}
