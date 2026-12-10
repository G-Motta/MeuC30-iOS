import XCTest
@testable import MeuC30

final class ParserTests: XCTestCase {
    private let captured: [UInt8] = [0xFF, 0x04, 0x00, 0x02, 0x00, 0x0A, 0x83, 0x07, 0x00, 0x5A]

    func testValidPacket() {
        var parser = PacketParser()
        let events = parser.append(captured, characteristicUUID: "1102")
        XCTAssertEqual(events.count, 1)
        guard case .packet(let packet) = events[0] else { return XCTFail("esperava pacote") }
        XCTAssertEqual(packet.command, 0x8307)
        XCTAssertEqual(packet.payload, [0x00, 0x5A]) // 90 decimal; componente não identificado
    }

    func testFragmentedPacket() {
        var parser = PacketParser()
        XCTAssertTrue(parser.append([0xFF], characteristicUUID: "1102").isEmpty)
        XCTAssertTrue(parser.append([0x04, 0x00, 0x02], characteristicUUID: "1102").isEmpty)
        XCTAssertEqual(parser.append([0x00, 0x0A, 0x83, 0x07, 0x00, 0x5A],
                                     characteristicUUID: "1102").count, 1)
    }

    func testConcatenatedPackets() {
        var parser = PacketParser()
        XCTAssertEqual(parser.append(captured + captured, characteristicUUID: "1102").count, 2)
    }

    func testInvalidHeaderFirstByte() {
        var parser = PacketParser()
        let events = parser.append([0x01, 0x02, 0x03], characteristicUUID: "1102")
        guard case .unknown = events[0] else { return XCTFail("esperava desconhecido") }
    }

    func testInvalidSecondByte() {
        var parser = PacketParser()
        let events = parser.append([0xFF, 0x05, 0x00, 0x00, 0x00, 0x0A, 0x83, 0x07],
                                   characteristicUUID: "1102")
        XCTAssertEqual(events.count, 1)
        guard case .unknown(let bytes, let reason) = events[0] else { return XCTFail("não pode virar pacote") }
        XCTAssertEqual(bytes.first, 0xFF)
        XCTAssertTrue(reason.contains("segundo byte"))
        XCTAssertTrue(parser.buffer.isEmpty)
    }

    func testInvalidThirdByte() {
        var parser = PacketParser()
        let events = parser.append([0xFF, 0x04, 0x01, 0x00, 0x00, 0x0A, 0x83, 0x07],
                                   characteristicUUID: "1102")
        guard case .unknown(_, let reason) = events[0] else { return XCTFail("não pode virar pacote") }
        XCTAssertTrue(reason.contains("terceiro byte"))
    }

    func testInvalidHeaderThenValidPacketResyncs() {
        var parser = PacketParser()
        let events = parser.append([0xFF, 0x09, 0x09] + captured, characteristicUUID: "1102")
        XCTAssertEqual(events.count, 2)
        guard case .unknown = events[0], case .packet = events[1] else {
            return XCTFail("esperava desconhecido + pacote válido")
        }
    }

    func testPayloadSmallerThanDeclaredWaits() {
        var parser = PacketParser()
        // Declara 4 bytes de payload, entrega 1: incompleto, fica no buffer.
        let events = parser.append([0xFF, 0x04, 0x00, 0x04, 0x00, 0x0A, 0x83, 0x07, 0x00],
                                   characteristicUUID: "1102")
        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(parser.buffer.count, 9)
    }

    func testPayloadLargerThanDeclaredExtraBytesAreNotSwallowed() {
        var parser = PacketParser()
        // Declara 0 de payload; bytes extras viram desconhecidos, não somem.
        let events = parser.append([0xFF, 0x04, 0x00, 0x00, 0x00, 0x0A, 0x83, 0x06, 0xAA, 0xBB],
                                   characteristicUUID: "1102")
        XCTAssertEqual(events.count, 2)
        guard case .packet(let packet) = events[0] else { return XCTFail("esperava pacote") }
        XCTAssertTrue(packet.payload.isEmpty)
        guard case .unknown(let bytes, _) = events[1] else { return XCTFail("extras devem ser desconhecidos") }
        XCTAssertEqual(bytes, [0xAA, 0xBB])
    }

    func testIncompletePacketStaysBuffered() {
        var parser = PacketParser()
        XCTAssertTrue(parser.append([0xFF, 0x04, 0x00, 0x02, 0x00],
                                     characteristicUUID: "1102").isEmpty)
        XCTAssertEqual(parser.buffer.count, 5)
    }

    func testBufferLimit() {
        var parser = PacketParser()
        let events = parser.append(Array(repeating: 0xFF, count: 600), characteristicUUID: "1102")
        guard case .unknown = events[0] else { return XCTFail("esperava descarte por limite") }
        XCTAssertTrue(parser.buffer.isEmpty)
    }

    func testUnknownDataPreserved() {
        var parser = PacketParser()
        let events = parser.append([0x10, 0x20, 0x30], characteristicUUID: "1102")
        guard case .unknown(let bytes, _) = events[0] else { return XCTFail("esperava desconhecido") }
        XCTAssertEqual(bytes, [0x10, 0x20, 0x30])
    }
}

final class DiagnosticQueueTests: XCTestCase {
    private let writeUUID = "00001101-D102-11E1-9B23-00025B00A5A5"
    private let notifyUUID = "00001102-D102-11E1-9B23-00025B00A5A5"
    private func item(_ spec: String, _ get: UInt16) -> DiagnosticQueue.Item {
        DiagnosticQueue.Item(id: UUID(), specID: spec, getCommand: get,
                             data: PeatsProtocol.frame(command: get))
    }

    func testNormalFlowWriteThenReply() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0307)
        queue.enqueue(a)
        XCTAssertEqual(queue.startNext(), a)
        XCTAssertEqual(queue.phase, .writing(itemID: a.id))
        // Resposta antes da escrita confirmada NÃO conclui.
        XCTAssertNil(queue.handleReply(command: 0x8307, vendor: 0x000A, characteristicUUID: notifyUUID, expectedCharacteristicUUID: notifyUUID))
        let result = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                               expectedCharacteristicUUID: writeUUID,
                                               errorMessage: nil)
        XCTAssertEqual(result, .accepted(item: a))
        XCTAssertEqual(queue.phase, .awaitingReply(itemID: a.id))
        XCTAssertEqual(queue.handleReply(command: 0x8307, vendor: 0x000A, characteristicUUID: notifyUUID, expectedCharacteristicUUID: notifyUUID), a)
        XCTAssertTrue(queue.isIdle)
    }

    func testWriteErrorFreesQueue() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306); let b = item("b", 0x0307)
        queue.enqueue(a); queue.enqueue(b)
        _ = queue.startNext()
        let result = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                               expectedCharacteristicUUID: writeUUID,
                                               errorMessage: "falha")
        XCTAssertEqual(result, .failed(item: a, message: "falha"))
        XCTAssertEqual(queue.startNext(), b)
    }

    func testReplyTimeoutOnlyAfterWriteConfirmed() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306)
        queue.enqueue(a); _ = queue.startNext()
        XCTAssertNil(queue.replyTimedOut()) // ainda escrevendo: timeout de resposta não se aplica
        _ = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                      expectedCharacteristicUUID: writeUUID, errorMessage: nil)
        XCTAssertEqual(queue.replyTimedOut(), a)
        XCTAssertTrue(queue.isIdle)
    }

    func testOutOfOrderReplyIgnored() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306)
        queue.enqueue(a); _ = queue.startNext()
        _ = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                      expectedCharacteristicUUID: writeUUID, errorMessage: nil)
        XCTAssertNil(queue.handleReply(command: 0x8307, vendor: 0x000A, characteristicUUID: notifyUUID, expectedCharacteristicUUID: notifyUUID)) // esperava 8306
        XCTAssertEqual(queue.phase, .awaitingReply(itemID: a.id))
    }

    func testDisconnectDuringWriteAndLateCallbackIgnored() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306); let b = item("b", 0x0307)
        queue.enqueue(a); _ = queue.startNext()
        queue.cancelAll() // desconexão durante envio
        XCTAssertTrue(queue.isIdle)
        queue.enqueue(b)
        XCTAssertEqual(queue.startNext(), b)
        // Callback atrasado da operação cancelada não conclui o item novo.
        let late = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                             expectedCharacteristicUUID: writeUUID,
                                             errorMessage: nil)
        XCTAssertEqual(late, .ignoredStale)
        XCTAssertEqual(queue.phase, .writing(itemID: b.id))
        // O callback real do item novo é aceito.
        let real = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                             expectedCharacteristicUUID: writeUUID,
                                             errorMessage: nil)
        XCTAssertEqual(real, .accepted(item: b))
    }

    func testWriteTimeoutThenLateCallbackIgnored() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306); let b = item("b", 0x0307)
        queue.enqueue(a); queue.enqueue(b)
        _ = queue.startNext()
        XCTAssertEqual(queue.writeTimedOut(), a)
        XCTAssertEqual(queue.startNext(), b)
        XCTAssertEqual(queue.handleWriteCallback(characteristicUUID: writeUUID,
                                                 expectedCharacteristicUUID: writeUUID,
                                                 errorMessage: nil),
                       .ignoredStale)
        XCTAssertEqual(queue.phase, .writing(itemID: b.id))
    }

    func testCallbackWrongCharacteristicIgnored() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306)
        queue.enqueue(a); _ = queue.startNext()
        let result = queue.handleWriteCallback(characteristicUUID: "FF15",
                                               expectedCharacteristicUUID: writeUUID,
                                               errorMessage: nil)
        XCTAssertEqual(result, .ignoredWrongCharacteristic)
        XCTAssertEqual(queue.phase, .writing(itemID: a.id))
    }

    func testNextOnlyAfterPreviousConcludes() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306); let b = item("b", 0x0307)
        queue.enqueue(a); queue.enqueue(b)
        XCTAssertEqual(queue.startNext(), a)
        XCTAssertNil(queue.startNext())
        _ = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                      expectedCharacteristicUUID: writeUUID, errorMessage: nil)
        XCTAssertNil(queue.startNext()) // aguardando resposta ainda é ocupação
        _ = queue.handleReply(command: 0x8306, vendor: 0x000A, characteristicUUID: notifyUUID, expectedCharacteristicUUID: notifyUUID)
        XCTAssertEqual(queue.startNext(), b)
    }

    func testCancelWhileAwaitingReply() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306)
        queue.enqueue(a); _ = queue.startNext()
        _ = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                      expectedCharacteristicUUID: writeUUID, errorMessage: nil)
        queue.cancelAll()
        XCTAssertTrue(queue.isIdle)
        XCTAssertNil(queue.handleReply(command: 0x8306, vendor: 0x000A, characteristicUUID: notifyUUID, expectedCharacteristicUUID: notifyUUID))
    }

    func testReconnectWithoutOldCallbackAcceptsLegitConfirmation() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306)
        queue.enqueue(a); _ = queue.startNext()
        _ = queue.writeTimedOut() // callback antigo esperado, mas nunca chega
        XCTAssertEqual(queue.expectedStaleCallbacks, 1)
        // Desconecta e reconecta: nova sessão limpa a expectativa.
        queue.beginNewSession()
        XCTAssertEqual(queue.expectedStaleCallbacks, 0)
        let b = item("b", 0x0307)
        queue.enqueue(b); _ = queue.startNext()
        let legit = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                              expectedCharacteristicUUID: writeUUID,
                                              errorMessage: nil)
        XCTAssertEqual(legit, .accepted(item: b))
    }

    func testDisconnectCancelDoesNotExpectStaleCallback() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306)
        queue.enqueue(a); _ = queue.startNext()
        queue.cancelAll(disconnected: true)
        XCTAssertEqual(queue.expectedStaleCallbacks, 0)
        let b = item("b", 0x0307)
        queue.enqueue(b); _ = queue.startNext()
        XCTAssertEqual(queue.handleWriteCallback(characteristicUUID: writeUUID,
                                                 expectedCharacteristicUUID: writeUUID,
                                                 errorMessage: nil),
                       .accepted(item: b))
    }

    func testReplyWrongVendorIgnored() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306)
        queue.enqueue(a); _ = queue.startNext()
        _ = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                      expectedCharacteristicUUID: writeUUID, errorMessage: nil)
        XCTAssertNil(queue.handleReply(command: 0x8306, vendor: 0x001D,
                                       characteristicUUID: notifyUUID,
                                       expectedCharacteristicUUID: notifyUUID))
        XCTAssertEqual(queue.phase, .awaitingReply(itemID: a.id))
    }

    func testReplyWrongCharacteristicIgnored() {
        var queue = DiagnosticQueue()
        let a = item("a", 0x0306)
        queue.enqueue(a); _ = queue.startNext()
        _ = queue.handleWriteCallback(characteristicUUID: writeUUID,
                                      expectedCharacteristicUUID: writeUUID, errorMessage: nil)
        XCTAssertNil(queue.handleReply(command: 0x8306, vendor: 0x000A,
                                       characteristicUUID: "FF14",
                                       expectedCharacteristicUUID: notifyUUID))
        XCTAssertEqual(queue.phase, .awaitingReply(itemID: a.id))
    }
}

final class SafetyTests: XCTestCase {
    func testBlockedCommandsHaveNoDiagnosticPath() {
        let ids = CommandRegistry.diagnosticGets.map(\.id)
        XCTAssertFalse(ids.contains("eq"))
        // v0.2.8: encontrar fones e modo filme removidos do registro;
        // ANC/EQ confirmados; toque/volume/cenas
        // liberados para teste (SET documentado, releitura confirma);
        // ANC adaptativo sem SET (não inferido); jogo sem SET.
        let allIDs = CommandRegistry.all.map(\.id)
        XCTAssertFalse(allIDs.contains("find-left"))
        XCTAssertFalse(allIDs.contains("find-right"))
        XCTAssertFalse(allIDs.contains("movie"))
        XCTAssertFalse(allIDs.contains("multipoint"))
        for spec in CommandRegistry.all where spec.setCommand != nil {
            switch spec.id {
            case "anc-mode", "eq":
                XCTAssertEqual(spec.status, .confirmed, spec.id)
            case "touch", "prompt-volume", "anc-level", "anc-env":
                XCTAssertEqual(spec.status, .untested, spec.id)
            default:
                XCTFail("SET inesperado no registro: \(spec.id)")
            }
        }
        XCTAssertNil(CommandRegistry.all.first { $0.id == "game" }?.setCommand)
        // v0.4.0: Adaptive liberado (SET 0365); gestos só leitura.
        XCTAssertEqual(CommandRegistry.all.first { $0.id == "anc-env" }?.setCommand, 0x0365)
        XCTAssertEqual(CommandRegistry.all.first { $0.id == "custom-keys" }?.getCommand, 0x03AA)
        XCTAssertNil(CommandRegistry.all.first { $0.id == "custom-keys" }?.setCommand)
    }

    func testEQClamp() {
        let clamped = EQModel.clamped([99, -99])
        XCTAssertEqual(clamped[0], 6)
        XCTAssertEqual(clamped[1], -6)
        XCTAssertEqual(clamped.count, EQModel.bands.count)
    }

    func testFrameBuilder() {
        XCTAssertEqual(PeatsProtocol.hex(PeatsProtocol.frame(command: 0x0307)),
                       "FF 04 00 00 00 0A 03 07")
    }
}

/// Mapeamento somente leitura da v0.2.4, contra os payloads reais
/// capturados no C30 do usuário em 2026-12-09.
final class ReadOnlyStateTests: XCTestCase {
    func testFirmwareTextConfirmed() {
        let payload = Array("S22_20251209_v0.7.5".utf8)
        XCTAssertEqual(ReadOnlyState.firmwareText(payload: payload), "S22_20251209_v0.7.5")
        XCTAssertNil(ReadOnlyState.firmwareText(payload: []))
        XCTAssertNil(ReadOnlyState.firmwareText(payload: [0x00, 0x64]))
    }

    func testPercentBatteriesAndPromptVolume() {
        XCTAssertEqual(ReadOnlyState.percent(payload: [0x00, 0x64]), 100) // 8306/8307
        XCTAssertEqual(ReadOnlyState.percent(payload: [0x00, 0x1E]), 30)  // 8323 estojo
        XCTAssertEqual(ReadOnlyState.percent(payload: [0x00, 0x2D]), 45)  // 8319 avisos
        XCTAssertNil(ReadOnlyState.percent(payload: [0x00]))
        XCTAssertNil(ReadOnlyState.percent(payload: [0x00, 0x65])) // >100 não interpreta
        XCTAssertNil(ReadOnlyState.percent(payload: [0x00, 0x64, 0x00]))
    }

    func testANCModeLabelsConfirmedByDifferential() {
        // Diferencial via app oficial neste aparelho (2026-12-10).
        XCTAssertEqual(ReadOnlyState.ancModeLabel(payload: [0x00, 0x00]), "Normal (confirmed)")
        XCTAssertEqual(ReadOnlyState.ancModeLabel(payload: [0x00, 0x01]), "ANC (confirmed)")
        XCTAssertEqual(ReadOnlyState.ancModeLabel(payload: [0x00, 0x02]), "Transparency (confirmed)")
        XCTAssertTrue(ReadOnlyState.ancModeLabel(payload: [0x00, 0x03])?.contains("Raw code 03") == true)
        XCTAssertNil(ReadOnlyState.ancModeLabel(payload: []))
    }

    func testTouchDisableOnConfirmed() {
        XCTAssertEqual(ReadOnlyState.touchDisableLabel(payload: [0x00, 0x01]), "On (confirmed)")
        XCTAssertTrue(ReadOnlyState.touchDisableLabel(payload: [0x00, 0x00])?.contains("not yet captured") == true)
    }

    func testANCScenesRawCodesActiveHighlighted() {
        let scenes = ReadOnlyState.ancScenes(payload: [0x12, 0x00, 0x13, 0x00, 0x14, 0x00, 0x11, 0x01])
        XCTAssertEqual(scenes?.map(\.codeHex), ["12", "13", "14", "11"])
        XCTAssertEqual(scenes?.map(\.isActive), [false, false, false, true])
        XCTAssertNil(ReadOnlyState.ancScenes(payload: [0x11]))
        XCTAssertNil(ReadOnlyState.ancScenes(payload: []))
    }

    func testEQBandLabelsMatchOfficialApp() {
        XCTAssertEqual(EQModel.bands.map(\.label),
                       ["20", "160", "300", "800", "1.8K", "2.8K", "5K", "8K", "16K"])
    }
}

final class EqualizerSnapTests: XCTestCase {
    func testSnapToHalfDBSteps() {
        XCTAssertEqual(EQModel.snapped(2.24), 2.0)
        XCTAssertEqual(EQModel.snapped(2.26), 2.5)
        XCTAssertEqual(EQModel.snapped(-0.24), 0.0)
        XCTAssertEqual(EQModel.snapped(-3.3), -3.5)
        XCTAssertEqual(EQModel.snapped(99), 6.0)
        XCTAssertEqual(EQModel.snapped(-99), -6.0)
    }

    func testFormattedDB() {
        XCTAssertEqual(EQModel.formattedDB(2.5), "+2.5 dB")
        XCTAssertEqual(EQModel.formattedDB(0), "0.0 dB")
        XCTAssertEqual(EQModel.formattedDB(-3), "-3.0 dB")
        XCTAssertEqual(EQModel.formattedDB(2.26), "+2.5 dB") // formata já quantizado
    }
}

/// v0.2.5: codificação do SET de modo ANC e estados de envio.
/// Valores 0/1/2 confirmados por diferencial no hardware (2026-12-10);
/// o frame segue FF 04 00 [len] [vendor] [comando] [payload].
final class ANCModeTests: XCTestCase {
    func testSetFrameEncoding() {
        XCTAssertEqual(PeatsProtocol.hex(ANCMode.normal.setFrame),
                       "FF 04 00 01 00 0A 03 11 00")
        XCTAssertEqual(PeatsProtocol.hex(ANCMode.anc.setFrame),
                       "FF 04 00 01 00 0A 03 11 01")
        XCTAssertEqual(PeatsProtocol.hex(ANCMode.transparency.setFrame),
                       "FF 04 00 01 00 0A 03 11 02")
    }

    func testModeFromReplyPayload() {
        XCTAssertEqual(ANCMode.fromReplyPayload([0x00, 0x00]), .normal)
        XCTAssertEqual(ANCMode.fromReplyPayload([0x00, 0x01]), .anc)
        XCTAssertEqual(ANCMode.fromReplyPayload([0x00, 0x02]), .transparency)
        XCTAssertNil(ANCMode.fromReplyPayload([0x00, 0x03])) // fora do trio: não interpreta
        XCTAssertNil(ANCMode.fromReplyPayload([0x01]))
        XCTAssertNil(ANCMode.fromReplyPayload([]))
    }

    func testSendStateInProgressAndLabels() {
        XCTAssertFalse(ANCModeSendState.idle.isInProgress)
        XCTAssertTrue(ANCModeSendState.sending(.anc).isInProgress)
        XCTAssertTrue(ANCModeSendState.awaitingConfirmation(.anc).isInProgress)
        XCTAssertFalse(ANCModeSendState.confirmed(.anc).isInProgress)
        XCTAssertFalse(ANCModeSendState.failed(.anc, "x").isInProgress)
        XCTAssertNil(ANCModeSendState.idle.label)
        XCTAssertTrue(ANCModeSendState.failed(.anc, "timeout").label?.contains("Nada foi reenviado") == true)
    }

    func testQueueSetItemCompletesOnWriteWithoutReply() {
        var queue = DiagnosticQueue()
        let set = DiagnosticQueue.Item(id: UUID(), specID: "anc-mode-set",
                                       getCommand: 0x0311, data: ANCMode.anc.setFrame,
                                       expectsReply: false)
        let confirm = DiagnosticQueue.Item(id: UUID(), specID: "anc-mode-confirm",
                                           getCommand: 0x0310,
                                           data: PeatsProtocol.frame(command: 0x0310))
        queue.enqueue(set); queue.enqueue(confirm)
        XCTAssertEqual(queue.startNext(), set)
        let result = queue.handleWriteCallback(
            characteristicUUID: "00001101-D102-11E1-9B23-00025B00A5A5",
            expectedCharacteristicUUID: "00001101-D102-11E1-9B23-00025B00A5A5",
            errorMessage: nil)
        XCTAssertEqual(result, .accepted(item: set))
        // Sem esperar ACK: a releitura já pode sair.
        XCTAssertEqual(queue.startNext(), confirm)
    }
}

/// v0.2.6: codificação dos frames de EQ (0E02, vendor 001D).
/// Vetores: payloads Classic da gravação do app oficial num C30 S22
/// de mesmo firmware — curva em zero (ajustes 0) tem que reproduzir
/// byte a byte. Ganho enviado = base Classic + ajuste do usuário.
final class EQApplyTests: XCTestCase {
    func testFlatCurveMatchesOfficialClassicFrames() {
        let expectedPayloads = [
            "09 01 FE F2 00 3C FD A8 18 00",
            "09 02 FE F2 01 E0 FE 20 16 66",
            "09 03 FE F2 03 84 FE D4 0C CC",
            "09 04 FE F2 09 60 FF 4C 10 00",
            "09 05 FE F2 15 18 00 BA 18 00",
            "09 06 FE F2 20 D0 00 B4 18 00",
            "09 07 FE F2 3A 98 FF 10 10 00",
            "09 08 FE F2 5D C0 00 F0 13 33",
            "09 09 FE F2 BB 80 00 F0 08 00",
        ]
        let frames = EQApply.frames(offsets: Array(repeating: 0, count: 9))
        XCTAssertEqual(frames.count, 9)
        for (frame, payload) in zip(frames, expectedPayloads) {
            XCTAssertEqual(PeatsProtocol.hex(frame),
                           "FF 04 00 0A 00 1D 0E 02 " + payload)
        }
    }

    func testOffsetAddedToBaseGainIncludingNegatives() {
        // Banda 20 Hz: base -10 + ajuste +6 = -4 dB -> -240 = FF 10.
        var offsets = Array(repeating: 0.0, count: 9)
        offsets[0] = 6
        XCTAssertEqual(PeatsProtocol.hex(EQApply.frames(offsets: offsets)[0]),
                       "FF 04 00 0A 00 1D 0E 02 09 01 FE F2 00 3C FF 10 18 00")
        // Banda 16K: base +4 + ajuste -6 = -2 dB -> -120 = FF 88;
        // frequência 16000x3 = 48000 = BB 80; Q 0,5x4096 = 08 00.
        offsets = Array(repeating: 0.0, count: 9)
        offsets[8] = -6
        XCTAssertEqual(PeatsProtocol.hex(EQApply.frames(offsets: offsets)[8]),
                       "FF 04 00 0A 00 1D 0E 02 09 09 FE F2 BB 80 FF 88 08 00")
        // Ajuste fora da faixa é quantizado/limitado antes de codificar.
        offsets[8] = -99
        XCTAssertEqual(PeatsProtocol.hex(EQApply.frames(offsets: offsets)[8]),
                       "FF 04 00 0A 00 1D 0E 02 09 09 FE F2 BB 80 FF 88 08 00")
    }

    func testSendStateLabelsNeverClaimConfirmation() {
        XCTAssertFalse(EQSendState.idle.isInProgress)
        XCTAssertTrue(EQSendState.sending(bandIndex: 0, presetName: "Classic", offsets: []).isInProgress)
        XCTAssertFalse(EQSendState.sent(presetName: "Classic", offsets: []).isInProgress)
        XCTAssertNil(EQSendState.idle.label)
        XCTAssertTrue(EQSendState.sent(presetName: "Classic", offsets: []).label?
            .contains("sem confirmação de leitura") == true)
        XCTAssertTrue(EQSendState.failed(bandLabel: "16K", reason: "x").label?
            .contains("banda 16K") == true)
        XCTAssertEqual(EQSendState.sent(presetName: "HIFI", offsets: [1, 2]).sentOffsets, [1, 2])
        XCTAssertEqual(EQSendState.sent(presetName: "HIFI", offsets: [1, 2]).sentPresetName, "HIFI")
        XCTAssertNil(EQSendState.idle.sentOffsets)
    }

    func testQueueEQFramesCompleteOnWriteWithoutReply() {
        var queue = DiagnosticQueue()
        let frames = EQApply.frames(offsets: Array(repeating: 0, count: 9))
        for (index, frame) in frames.enumerated() {
            queue.enqueue(DiagnosticQueue.Item(
                id: UUID(), specID: "eq-band-\(index + 1)",
                getCommand: EQApply.command, data: frame, expectsReply: false))
        }
        for _ in 0..<9 {
            XCTAssertNotNil(queue.startNext())
            let result = queue.handleWriteCallback(
                characteristicUUID: "00001101-D102-11E1-9B23-00025B00A5A5",
                expectedCharacteristicUUID: "00001101-D102-11E1-9B23-00025B00A5A5",
                errorMessage: nil)
            guard case .accepted = result else {
                return XCTFail("escrita de frame EQ não aceita: \(result)")
            }
        }
        XCTAssertTrue(queue.isIdle)
    }
}

/// v0.2.7: módulo de bateria. Aceitação estrita e frescor honesto;
/// nenhum valor velho/inválido vira percentual atual.
final class BatteryMonitorTests: XCTestCase {
    private let notifyUUID = "00001102-D102-11E1-9B23-00025B00A5A5"
    private var now = Date(timeIntervalSince1970: 1_000_000)

    private func makeMonitor() -> BatteryMonitor {
        var monitor = BatteryMonitor(clock: { [weak self] in self?.now ?? Date() })
        monitor.beginSession()
        return monitor
    }

    @discardableResult
    private func ingest(_ monitor: inout BatteryMonitor, command: UInt16 = 0x8306,
                        vendor: UInt16 = 0x000A, uuid: String? = nil,
                        payload: [UInt8], source: BatterySource = .periodic,
                        sessionID: Int? = nil, date: Date? = nil)
        -> BatteryMonitor.IngestResult {
        monitor.ingest(command: command, vendor: vendor,
                       characteristicUUID: uuid ?? notifyUUID,
                       expectedCharacteristicUUID: notifyUUID,
                       payload: payload, source: source,
                       sessionID: sessionID ?? monitor.sessionID, date: date)
    }

    func testAcceptsZeroAndHundredAndCaseConfirmed() {
        var monitor = makeMonitor()
        XCTAssertEqual(ingest(&monitor, payload: [0x00, 0]),
                       .accepted(component: .left, percent: 0))
        XCTAssertEqual(ingest(&monitor, command: 0x8323, payload: [0x00, 0x1E]),
                       .accepted(component: .case_, percent: 30))
        let reading = monitor.reading(for: .case_)
        XCTAssertEqual(reading.percent, 30)
        XCTAssertEqual(reading.availability, .confirmed)
        XCTAssertEqual(reading.confidence, .confirmed)
        XCTAssertEqual(monitor.reading(for: .left).confidence, .hypothesis)
    }

    func testRejects101AndBadPayloadLengths() {
        var monitor = makeMonitor()
        guard case .rejected = ingest(&monitor, payload: [0x00, 101]) else {
            return XCTFail("101% deveria ser rejeitado")
        }
        guard case .rejected = ingest(&monitor, payload: [0x00]) else {
            return XCTFail("payload de 1 byte deveria ser rejeitado")
        }
        guard case .rejected = ingest(&monitor, payload: [0x00, 50, 0x00]) else {
            return XCTFail("payload de 3 bytes deveria ser rejeitado")
        }
        XCTAssertNil(monitor.reading(for: .left).percent)
        XCTAssertEqual(monitor.reading(for: .left).availability, .unknown)
    }

    func testRejectsNonZeroStatusVendorAndCharacteristic() {
        var monitor = makeMonitor()
        // v0.4.0: status 01/02 é ignorado (como no app oficial);
        // status fora de 00/01/02 não é interpretado.
        XCTAssertEqual(ingest(&monitor, payload: [0x01, 90]),
                       .accepted(component: .left, percent: 90))
        XCTAssertEqual(ingest(&monitor, payload: [0x02, 80]),
                       .accepted(component: .left, percent: 80))
        guard case .rejected = ingest(&monitor, payload: [0x03, 90]) else {
            return XCTFail("status 03 deveria ser rejeitado")
        }
        // FF é desconhecido, nunca percentual; preserva leitura boa.
        guard case .rejected = ingest(&monitor, payload: [0x00, 0xFF]) else {
            return XCTFail("FF deveria ser rejeitado como desconhecido")
        }
        XCTAssertEqual(monitor.reading(for: .left).percent, 80)
        guard case .rejected = ingest(&monitor, vendor: 0x001D, payload: [0x00, 90]) else {
            return XCTFail("vendor errado deveria ser rejeitado")
        }
        guard case .rejected = ingest(&monitor, uuid: "FF14", payload: [0x00, 90]) else {
            return XCTFail("característica errada deveria ser rejeitada")
        }
        XCTAssertEqual(ingest(&monitor, command: 0x8310, payload: [0x00, 1]), .notBattery)
    }

    func testInvalidPreservesPreviousGoodReading() {
        var monitor = makeMonitor()
        ingest(&monitor, payload: [0x00, 80])
        ingest(&monitor, payload: [0x00, 200])
        ingest(&monitor, vendor: 0x001D, payload: [0x00, 10])
        let reading = monitor.reading(for: .left)
        XCTAssertEqual(reading.percent, 80)
        XCTAssertEqual(reading.availability, .confirmed)
    }

    func testAbsentUnknownAndTimeoutUnavailable() {
        var monitor = makeMonitor()
        XCTAssertEqual(monitor.reading(for: .case_).availability, .unknown)
        XCTAssertNil(monitor.reading(for: .case_).percent)
        monitor.markReadFailed(.case_, sessionID: monitor.sessionID)
        XCTAssertEqual(monitor.reading(for: .case_).availability, .unavailable)
        XCTAssertNil(monitor.reading(for: .case_).percent)
    }

    func testRepeatedUpdatesTimestampAndOutOfOrderRejected() {
        var monitor = makeMonitor()
        ingest(&monitor, payload: [0x00, 80])
        now = now.addingTimeInterval(60)
        ingest(&monitor, payload: [0x00, 80])
        XCTAssertEqual(monitor.reading(for: .left).lastUpdated, now)
        let older = now.addingTimeInterval(-30)
        guard case .rejected = ingest(&monitor, payload: [0x00, 70], date: older) else {
            return XCTFail("pacote fora de ordem deveria ser rejeitado")
        }
        XCTAssertEqual(monitor.reading(for: .left).percent, 80)
    }

    func testOldSessionPacketDiscarded() {
        var monitor = makeMonitor()
        let oldSession = monitor.sessionID
        monitor.endSession()
        monitor.beginSession()
        guard case .rejected = ingest(&monitor, payload: [0x00, 55],
                                      sessionID: oldSession) else {
            return XCTFail("pacote de sessão antiga deveria ser descartado")
        }
        XCTAssertNil(monitor.reading(for: .left).percent)
    }

    func testDisconnectStaleAndReconnectStaysStale() {
        var monitor = makeMonitor()
        ingest(&monitor, payload: [0x00, 80])
        monitor.endSession()
        XCTAssertEqual(monitor.reading(for: .left).availability, .stale)
        XCTAssertEqual(monitor.reading(for: .left).percent, 80)
        monitor.beginSession()
        XCTAssertEqual(monitor.reading(for: .left).availability, .stale)
        ingest(&monitor, payload: [0x00, 79])
        XCTAssertEqual(monitor.reading(for: .left).availability, .confirmed)
        XCTAssertEqual(monitor.reading(for: .left).percent, 79)
    }

    func testStaleByClockAfterThreeMinutes() {
        var monitor = makeMonitor()
        ingest(&monitor, payload: [0x00, 80])
        now = now.addingTimeInterval(181)
        XCTAssertEqual(monitor.reading(for: .left).availability, .stale)
        monitor.refresh()
        XCTAssertEqual(monitor.reading(for: .left).availability, .stale)
    }

    func testSpontaneousValidAcceptedWithSource() {
        var monitor = makeMonitor()
        XCTAssertEqual(ingest(&monitor, command: 0x8307, payload: [0x00, 64],
                              source: .spontaneous),
                       .accepted(component: .right, percent: 64))
        XCTAssertEqual(monitor.reading(for: .right).source, .spontaneous)
    }

    func testFailedReadAfterValidThisSessionKeepsConfirmed() {
        var monitor = makeMonitor()
        ingest(&monitor, payload: [0x00, 80])
        monitor.markReadFailed(.left, sessionID: monitor.sessionID)
        XCTAssertEqual(monitor.reading(for: .left).availability, .confirmed)
        XCTAssertEqual(monitor.reading(for: .left).percent, 80)
    }
}


/// Controles liberados na v0.2.8: frames SET documentados e
/// confirmação somente pela releitura.
final class ControlsTests: XCTestCase {
    func testTouchDisableFrames() {
        XCTAssertEqual(PeatsProtocol.hex(ScalarControl.touchDisableFrame(on: true)),
                       "FF 04 00 01 00 0A 03 13 01")
        XCTAssertEqual(PeatsProtocol.hex(ScalarControl.touchDisableFrame(on: false)),
                       "FF 04 00 01 00 0A 03 13 00")
    }

    func testPromptVolumeFrameAndClamp() {
        XCTAssertEqual(PeatsProtocol.hex(ScalarControl.promptVolumeFrame(45)),
                       "FF 04 00 01 00 0A 03 20 2D")
        XCTAssertEqual(ScalarControl.clampedPromptVolume(-5), 0)
        XCTAssertEqual(ScalarControl.clampedPromptVolume(150), 100)
        XCTAssertEqual(ScalarControl.promptVolumeFrame(150),
                       ScalarControl.promptVolumeFrame(100))
    }

    func testANCSceneFrame() {
        XCTAssertEqual(PeatsProtocol.hex(ScalarControl.ancSceneFrame(code: 0x14)),
                       "FF 04 00 01 00 0A 03 25 14")
    }

    func testScalarConfirmationOnlyOnTargetValue() {
        XCTAssertTrue(ScalarControl.scalarConfirmed(payload: [0x00, 0x01], target: 1))
        XCTAssertFalse(ScalarControl.scalarConfirmed(payload: [0x00, 0x00], target: 1))
        XCTAssertFalse(ScalarControl.scalarConfirmed(payload: [0x01], target: 1))
        XCTAssertTrue(ScalarControl.scalarConfirmed(payload: [0x00, 0x2D], target: 45))
    }

    func testSceneConfirmationOnlyWhenTargetActive() {
        let payload: [UInt8] = [0x12, 0x00, 0x13, 0x00, 0x14, 0x01, 0x11, 0x00]
        XCTAssertTrue(ScalarControl.sceneConfirmed(payload: payload, targetCode: 0x14))
        XCTAssertFalse(ScalarControl.sceneConfirmed(payload: payload, targetCode: 0x11))
        XCTAssertFalse(ScalarControl.sceneConfirmed(payload: [0x14], targetCode: 0x14))
    }

    func testControlSendStateLabels() {
        XCTAssertFalse(ControlSendState.idle.isInProgress)
        XCTAssertTrue(ControlSendState.sending("x").isInProgress)
        XCTAssertTrue(ControlSendState.awaitingConfirmation("x").isInProgress)
        XCTAssertFalse(ControlSendState.confirmed("x").isInProgress)
        XCTAssertTrue(ControlSendState.failed("x", "timeout").label?
            .contains("Nada foi reenviado") == true)
    }
}


/// v0.4.0: parser FF03, listas com cabeçalho 00, gestos somente
/// leitura, presets oficiais, Adaptive e advertisement redigido.
final class V040Tests: XCTestCase {
    func testParserAcceptsFF03() {
        var parser = PacketParser()
        let events = parser.append(
            [0xFF, 0x03, 0x00, 0x02, 0x00, 0x0A, 0x83, 0x07, 0x00, 0x5A],
            characteristicUUID: "1102")
        XCTAssertEqual(events.count, 1)
        guard case .packet(let packet) = events[0] else { return XCTFail("esperava pacote FF03") }
        XCTAssertEqual(packet.command, 0x8307)
        XCTAssertEqual(packet.payload, [0x00, 0x5A])
    }

    func testSceneListWithOddHeaderByte() {
        let scenes = ReadOnlyState.ancScenes(
            payload: [0x00, 0x12, 0x00, 0x13, 0x00, 0x14, 0x00, 0x11, 0x01])
        XCTAssertEqual(scenes?.map(\.codeHex), ["12", "13", "14", "11"])
        XCTAssertEqual(scenes?.map(\.isActive), [false, false, false, true])
        // Ímpar sem cabeçalho 00 continua não interpretado.
        XCTAssertNil(ReadOnlyState.ancScenes(payload: [0x12, 0x00, 0x11]))
    }

    func testGestureMappingS22PairsAndLabels() {
        // Pares do relatório S22 de mesmo firmware (sem status byte).
        let payload: [UInt8] = [0x01, 0x02, 0x02, 0x01, 0x03, 0x07, 0x04, 0x03,
                                0x05, 0x04, 0x06, 0x08, 0x07, 0x05, 0x08, 0x06]
        let gestures = ReadOnlyState.customKeys(payload: payload)
        XCTAssertEqual(gestures?.count, 8)
        XCTAssertEqual(gestures?.first?.gestureLabel, "Tap Left")
        XCTAssertEqual(gestures?.first?.actionLabel, "Volume down")
        XCTAssertEqual(gestures?[2].gestureLabel, "Double tap Left")
        XCTAssertEqual(gestures?[2].actionLabel, "ANC cycle")
        XCTAssertEqual(gestures?.last?.gestureLabel, "Hold Right")
        XCTAssertEqual(gestures?.last?.actionLabel, "Next track")
        // Variante com cabeçalho 00 (payload ímpar) também lê.
        XCTAssertEqual(ReadOnlyState.customKeys(payload: [0x00] + payload)?.count, 8)
        // Ação/gesto fora da tabela: genérico honesto, sem código cru.
        let unknown = ReadOnlyState.customKeys(payload: [0x09, 0x7F])
        XCTAssertEqual(unknown?.first?.gestureLabel, "Unknown gesture")
        XCTAssertEqual(unknown?.first?.actionLabel, "Unknown action")
        XCTAssertNil(ReadOnlyState.customKeys(payload: []))
    }

    func testOfficialPresetsTwelveCurves() {
        XCTAssertEqual(EQModel.presets.count, 12)
        XCTAssertEqual(EQModel.presets.map(\.name),
                       ["Classic", "Bass boost", "Bass reduction",
                        "Treble enhancement", "Electronic", "Popular",
                        "Classical Music", "Rock&roll", "Folk",
                        "Book Whisper", "HIFI", "ACG"])
        for preset in EQModel.presets {
            XCTAssertEqual(preset.bands.count, 9, preset.name)
        }
        // Bass boost move a primeira banda: 50 Hz, Q 1,0, ganho +2.
        let bass = EQModel.preset(named: "Bass boost")
        XCTAssertEqual(bass.bands[0].hz, 50)
        XCTAssertEqual(bass.bands[0].q, 1.0)
        XCTAssertEqual(bass.bands[0].gainDB, 2.0)
        let frames = EQApply.frames(preset: bass,
                                    offsets: Array(repeating: 0, count: 9))
        XCTAssertEqual(PeatsProtocol.hex(frames[0]),
                       "FF 04 00 0A 00 1D 0E 02 09 01 FE F2 00 96 00 78 10 00")
        // Ajuste manual soma ao ganho do preset: +2 +1 = +3 dB.
        var offsets = Array(repeating: 0.0, count: 9)
        offsets[0] = 1
        XCTAssertEqual(PeatsProtocol.hex(EQApply.frames(preset: bass, offsets: offsets)[0]),
                       "FF 04 00 0A 00 1D 0E 02 09 01 FE F2 00 96 00 B4 10 00")
    }

    func testAdaptiveFrames() {
        XCTAssertEqual(PeatsProtocol.hex(ScalarControl.adaptiveFrame(on: true)),
                       "FF 04 00 01 00 0A 03 65 01")
        XCTAssertEqual(PeatsProtocol.hex(ScalarControl.adaptiveFrame(on: false)),
                       "FF 04 00 01 00 0A 03 65 00")
        XCTAssertEqual(PeatsProtocol.hex(ScalarControl.ancSceneFrame(
            code: ScalarControl.adaptiveSceneCode)),
                       "FF 04 00 01 00 0A 03 25 11")
    }

    func testAdvertisementRedactionOmitsAddress() {
        // Estrutura documentada: company, 'S'+código, 3 bytes de
        // bateria candidatos, endereço (6), 00, versão ASCII.
        let bytes: [UInt8] = [0x0E, 0x00, 0x53, 0x16, 0x46, 0x46, 0x1E,
                              0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,
                              0x00] + Array("0.7.5".utf8)
        let text = AdvertisementLog.redactedManufacturerDescription(bytes)
        XCTAssertTrue(text.contains("endereço omitido"))
        XCTAssertTrue(text.contains("0E 00 53 16 46 46 1E"))
        for leaked in ["AA", "BB", "CC", "DD", "EE", "FF"] {
            XCTAssertFalse(text.contains(leaked), "byte de endereço vazou: \(leaked)")
        }
        // Formato não reconhecido: só comprimento + hash, sem bytes.
        let unknown = AdvertisementLog.redactedManufacturerDescription([0x01, 0x02, 0x03])
        XCTAssertTrue(unknown.contains("3 bytes"))
        XCTAssertFalse(unknown.contains("01 02 03"))
    }
}

final class V050Tests: XCTestCase {
    func testBatteryLevelBandBoundaries() {
        XCTAssertEqual(BatteryLevelBand.forPercent(100), .green)
        XCTAssertEqual(BatteryLevelBand.forPercent(70), .green)
        XCTAssertEqual(BatteryLevelBand.forPercent(69), .yellow)
        XCTAssertEqual(BatteryLevelBand.forPercent(20), .yellow)
        XCTAssertEqual(BatteryLevelBand.forPercent(19), .red)
        XCTAssertEqual(BatteryLevelBand.forPercent(0), .red)
        // Sem dado válido, nenhuma faixa (nada inventado).
        XCTAssertNil(BatteryLevelBand.forPercent(nil))
        XCTAssertNil(BatteryLevelBand.forPercent(101))
        XCTAssertNil(BatteryLevelBand.forPercent(-1))
    }

    func testConnectedContentOnlyWhenReady() {
        XCTAssertTrue(DisplayVisibility.showsConnectedContent(isReady: true))
        XCTAssertFalse(DisplayVisibility.showsConnectedContent(isReady: false))
        XCTAssertTrue(DisplayVisibility.showsModel(isReady: true))
        XCTAssertFalse(DisplayVisibility.showsModel(isReady: false))
        XCTAssertTrue(DisplayVisibility.showsBattery(isReady: true))
        XCTAssertFalse(DisplayVisibility.showsBattery(isReady: false))
    }

    func testSceneOnlyInANCMode() {
        XCTAssertTrue(DisplayVisibility.showsScene(mode: .anc))
        XCTAssertFalse(DisplayVisibility.showsScene(mode: .normal))
        XCTAssertFalse(DisplayVisibility.showsScene(mode: .transparency))
        XCTAssertFalse(DisplayVisibility.showsScene(mode: nil))
    }
}

final class V060Tests: XCTestCase {
    func testBatterySnapshotRoundTripAndStale() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let snapshot = BatterySnapshot(leftPercent: 70, rightPercent: 69,
                                       casePercent: 30, updatedAt: now)
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(BatterySnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
        XCTAssertFalse(snapshot.isStale(now: now.addingTimeInterval(60)))
        XCTAssertTrue(snapshot.isStale(now: now.addingTimeInterval(16 * 60)))
        // Sem horário = desatualizado; sem valor = indisponível.
        let empty = BatterySnapshot(leftPercent: nil, rightPercent: nil,
                                    casePercent: nil, updatedAt: nil)
        XCTAssertTrue(empty.isStale(now: now))
        XCTAssertFalse(empty.hasAnyValue)
    }

    func testBatterySnapshotInvalidPercentIsUnavailable() {
        let snapshot = BatterySnapshot(leftPercent: 101, rightPercent: -1,
                                       casePercent: 100, updatedAt: Date())
        XCTAssertNil(snapshot.left)
        XCTAssertNil(snapshot.right)
        XCTAssertEqual(snapshot.case_, 100)
        XCTAssertEqual(SharedBatteryBand.forPercent(70), .green)
        XCTAssertEqual(SharedBatteryBand.forPercent(20), .yellow)
        XCTAssertEqual(SharedBatteryBand.forPercent(19), .red)
        XCTAssertNil(SharedBatteryBand.forPercent(nil))
    }

    func testLowBatteryAlertsOnceAndRearmsAbove25() {
        var state = LowBatteryAlertState()
        XCTAssertFalse(state.evaluate(component: "Left", percent: 20))
        XCTAssertTrue(state.evaluate(component: "Left", percent: 19))
        // Não repete enquanto continuar baixo.
        XCTAssertFalse(state.evaluate(component: "Left", percent: 10))
        // 25 ainda não rearma; acima de 25 sim.
        XCTAssertFalse(state.evaluate(component: "Left", percent: 25))
        XCTAssertFalse(state.evaluate(component: "Left", percent: 19))
        XCTAssertFalse(state.evaluate(component: "Left", percent: 26))
        XCTAssertTrue(state.evaluate(component: "Left", percent: 19))
        // Componentes são independentes; sem dado, nada muda.
        XCTAssertTrue(state.evaluate(component: "Case", percent: 5))
        XCTAssertFalse(state.evaluate(component: "Right", percent: nil))
    }

    func testEQEffectiveGainsAndYFraction() {
        let gains = EQCurveMath.effectiveGains(
            baseGains: [-10, 3.1, 4], offsets: [6, -0.5])
        XCTAssertEqual(gains, [-4, 2.6, 4])
        XCTAssertEqual(EQCurveMath.yFraction(gainDB: 12), 0, accuracy: 0.001)
        XCTAssertEqual(EQCurveMath.yFraction(gainDB: -18), 1, accuracy: 0.001)
        XCTAssertEqual(EQCurveMath.yFraction(gainDB: 0), 0.4, accuracy: 0.001)
        // Fora da faixa de exibição: clamp, sem sair do gráfico.
        XCTAssertEqual(EQCurveMath.yFraction(gainDB: 30), 0, accuracy: 0.001)
        XCTAssertEqual(EQCurveMath.yFraction(gainDB: -30), 1, accuracy: 0.001)
    }

    func testAutoReconnectPolicy() {
        func attempt(known: Bool = true, manual: Bool = false,
                     ready: Bool = false, busy: Bool = false,
                     attempted: Bool = false) -> Bool {
            AutoReconnectPolicy.shouldAttempt(
                hasKnownPeripheral: known,
                userDisconnectedManually: manual,
                isReady: ready,
                isBusyConnectingOrScanning: busy,
                alreadyAttemptedThisForeground: attempted)
        }
        XCTAssertTrue(attempt())
        // Sem conexão anterior, nunca reconecta sozinho.
        XCTAssertFalse(attempt(known: false))
        // Desconexão manual é respeitada.
        XCTAssertFalse(attempt(manual: true))
        XCTAssertFalse(attempt(ready: true))
        XCTAssertFalse(attempt(busy: true))
        XCTAssertFalse(attempt(attempted: true))
    }
}

final class V061Tests: XCTestCase {
    func testBatteryBarFillFraction() {
        XCTAssertEqual(BatteryBarFill.fraction(percent: 100), 1)
        XCTAssertEqual(BatteryBarFill.fraction(percent: 70), 0.7, accuracy: 0.001)
        XCTAssertEqual(BatteryBarFill.fraction(percent: 0), 0)
        // Sem dado válido: barra vazia, nada inventado.
        XCTAssertEqual(BatteryBarFill.fraction(percent: nil), 0)
        XCTAssertEqual(BatteryBarFill.fraction(percent: 101), 0)
        XCTAssertEqual(BatteryBarFill.fraction(percent: -1), 0)
    }
}

final class V062Tests: XCTestCase {
    func testPullRefreshPolicy() {
        // Conectado: relê bateria + estados.
        XCTAssertEqual(PullRefreshPolicy.action(
            isReady: true, isBusyConnectingOrScanning: false,
            hasKnownPeripheral: true), .reread)
        XCTAssertEqual(PullRefreshPolicy.action(
            isReady: true, isBusyConnectingOrScanning: false,
            hasKnownPeripheral: false), .reread)
        // Conexão/varredura em andamento: só aguarda assentar.
        XCTAssertEqual(PullRefreshPolicy.action(
            isReady: false, isBusyConnectingOrScanning: true,
            hasKnownPeripheral: true), .waitBusy)
        // Desconectado com periférico conhecido: reconecta nele
        // (gesto explícito pode procurar após desconexão manual).
        XCTAssertEqual(PullRefreshPolicy.action(
            isReady: false, isBusyConnectingOrScanning: false,
            hasKnownPeripheral: true), .reconnectKnown)
        // Sem conexão anterior: procura.
        XCTAssertEqual(PullRefreshPolicy.action(
            isReady: false, isBusyConnectingOrScanning: false,
            hasKnownPeripheral: false), .scan)
    }
}
