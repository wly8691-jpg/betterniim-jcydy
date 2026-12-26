import Foundation
import Testing

@testable import NiimbotKit

@Suite("Packet stream reassembly")
struct PacketStreamParserTests {
    private func heartbeat() -> [UInt8] {
        NiimbotPacket(response: .heartbeatAdvanced1, data: [0x01]).encoded()
    }

    @Test("A whole packet in one chunk is returned immediately")
    func singlePacket() {
        var parser = PacketStreamParser()
        let packets = parser.append(heartbeat())
        #expect(packets.count == 1)
        #expect(packets.first?.responseCommand == .heartbeatAdvanced1)
        #expect(parser.bufferedByteCount == 0)
    }

    @Test("Two packets in one chunk both come back, in order")
    func twoPacketsInOneChunk() {
        var parser = PacketStreamParser()
        let bytes = NiimbotPacket(response: .setDensity, data: [0x01]).encoded()
            + NiimbotPacket(response: .setLabelType, data: [0x01]).encoded()
        let packets = parser.append(bytes)
        #expect(packets.map(\.responseCommand) == [.setDensity, .setLabelType])
    }

    @Test("A packet split across chunks is held until complete", arguments: 1 ... 7)
    func splitAcrossChunks(chunkSize: Int) {
        var parser = PacketStreamParser()
        let bytes = heartbeat()
        var collected: [AnyNiimbotPacket] = []

        var offset = 0
        while offset < bytes.count {
            let end = min(offset + chunkSize, bytes.count)
            collected += parser.append(Array(bytes[offset ..< end]))
            offset = end
        }

        #expect(collected.count == 1)
        #expect(parser.bufferedByteCount == 0)
    }

    @Test("Leading rubbish is discarded and counted, and the packet still arrives")
    func resynchronises() {
        var parser = PacketStreamParser()
        let packets = parser.append([0x00, 0xFF, 0x12] + heartbeat())
        #expect(packets.count == 1)
        #expect(parser.droppedByteCount == 3)
    }

    @Test("A lone 0x55 at the end of a chunk is kept for its partner")
    func keepsPartialHead() {
        var parser = PacketStreamParser()
        #expect(parser.append([0x55]).isEmpty)
        #expect(parser.bufferedByteCount == 1)
        #expect(parser.droppedByteCount == 0)

        let packets = parser.append(Array(heartbeat().dropFirst()))
        #expect(packets.count == 1)
    }

    @Test("A corrupt packet is dropped without losing the one after it")
    func survivesCorruption() {
        var parser = PacketStreamParser()
        var broken = heartbeat()
        broken[4] ^= 0xFF

        let packets = parser.append(broken + heartbeat())
        #expect(parser.corruptPacketCount == 1)
        #expect(packets.count == 1, "the following packet must still be delivered")
    }

    @Test("A payload containing 0x55 0x55 does not derail the parser")
    func payloadContainingHead() {
        var parser = PacketStreamParser()
        let tricky = NiimbotPacket(
            response: .printerStatusData,
            data: [0x55, 0x55, 0xAA, 0xAA, 0x01]
        )
        let packets = parser.append(tricky.encoded())
        #expect(packets.count == 1)
        #expect(packets.first?.data == [0x55, 0x55, 0xAA, 0xAA, 0x01])
    }

    @Test("A false header inside noise is skipped rather than swallowing real data")
    func skipsFalseHeader() {
        var parser = PacketStreamParser()
        // `55 55` followed by a length that does not land on a tail.
        let decoy: [UInt8] = [0x55, 0x55, 0x99, 0x02, 0x00, 0x00, 0x00, 0x00]
        let packets = parser.append(decoy + heartbeat())
        #expect(packets.count == 1)
        #expect(packets.first?.responseCommand == .heartbeatAdvanced1)
    }

    @Test("Firmware frames are recognised by their command byte")
    func firmwareFrame() {
        var parser = PacketStreamParser()
        let frame = NiimbotCRC32Packet(
            request: .firmwareChunk, chunkNumber: 7, data: [0x01, 0x02, 0x03]
        )
        let packets = parser.append(frame.encoded())
        #expect(packets.count == 1)
        if case let .crc32(decoded) = packets[0] {
            #expect(decoded.chunkNumber == 7)
            #expect(decoded.data == [0x01, 0x02, 0x03])
        } else {
            Issue.record("expected a firmware frame, got \(packets[0])")
        }
    }

    @Test("The buffer is capped so a desynchronised stream cannot grow without bound")
    func capsBuffer() {
        var parser = PacketStreamParser()
        // 0x55 bytes look like the start of a header, so they are the worst case
        // for a parser that only trims on a failed match.
        _ = parser.append([UInt8](repeating: 0x55, count: PacketStreamParser.maximumBufferSize * 2))
        #expect(parser.bufferedByteCount <= PacketStreamParser.maximumBufferSize)
    }

    @Test("Noise with no header at all is dropped entirely")
    func dropsPureNoise() {
        var parser = PacketStreamParser()
        let packets = parser.append([UInt8](repeating: 0x11, count: 64))
        #expect(packets.isEmpty)
        #expect(parser.bufferedByteCount == 0)
        #expect(parser.droppedByteCount == 64)
    }

    @Test("Resetting clears the buffer and the counters")
    func resets() {
        var parser = PacketStreamParser()
        _ = parser.append([0x00, 0x55])
        parser.reset()
        #expect(parser.bufferedByteCount == 0)
        #expect(parser.droppedByteCount == 0)
        #expect(parser.corruptPacketCount == 0)
    }

    @Test("A long stream of packets arriving one byte at a time all come through")
    func byteAtATime() {
        var parser = PacketStreamParser()
        let commands: [ResponseCommand] = [
            .printStart, .pageStart, .setPageSize, .pageEnd, .printEnd, .printStatus,
        ]
        var bytes: [UInt8] = []
        for command in commands {
            bytes += NiimbotPacket(response: command, data: [0x01, 0x02]).encoded()
        }

        var collected: [AnyNiimbotPacket] = []
        for byte in bytes { collected += parser.append([byte]) }

        #expect(collected.compactMap(\.responseCommand) == commands)
    }
}
