import Foundation
import Testing

@testable import NiimbotKit

@Suite("Packet framing")
struct PacketTests {
    @Test("A packet encodes to head, command, length, data, checksum, tail")
    func encodesFrame() {
        let packet = NiimbotPacket(command: 0xDC, data: [0x01])
        #expect(packet.encoded() == [0x55, 0x55, 0xDC, 0x01, 0x01, 0xDC, 0xAA, 0xAA])
    }

    @Test("The checksum is the exclusive-or of command, length and payload")
    func checksum() {
        // 0x21 ^ 0x01 ^ 0x03 == 0x23
        let packet = NiimbotPacket(request: .setDensity, data: [0x03])
        #expect(packet.checksum == 0x23)
    }

    @Test("An empty payload still checksums command against length")
    func checksumWithEmptyPayload() {
        let packet = NiimbotPacket(command: 0xF3, data: [])
        #expect(packet.checksum == 0xF3)
        #expect(packet.encoded() == [0x55, 0x55, 0xF3, 0x00, 0xF3, 0xAA, 0xAA])
    }

    @Test("Connect is the one command framed with a leading 0x03")
    func connectPrefix() {
        let connect = PacketBuilder.connect().encoded()
        #expect(connect.first == 0x03)
        #expect(Array(connect.dropFirst().prefix(2)) == NiimbotPacket.head)

        // Nothing else gets the prefix.
        #expect(PacketBuilder.printStatus().encoded().first == 0x55)
    }

    @Test("Encoding then decoding returns the same packet")
    func roundTrip() throws {
        for command in RequestCommand.allCases {
            let payload: [UInt8] = [0x01, 0x02, 0x03, UInt8(command.rawValue)]
            let original = NiimbotPacket(request: command, data: payload)
            var bytes = original.encoded()
            // Strip the Connect prefix, which is framing rather than packet.
            if command == .connect { bytes.removeFirst() }

            let decoded = try NiimbotPacket.decode(bytes)
            #expect(decoded.command == original.command)
            #expect(decoded.data == original.data)
        }
    }

    @Test("A 255-byte payload is the largest that fits the length field")
    func maximumPayload() throws {
        let payload = [UInt8](repeating: 0xAB, count: 255)
        let packet = NiimbotPacket(command: 0x85, data: payload)
        #expect(packet.encodedSize == 262)
        let decoded = try NiimbotPacket.decode(packet.encoded())
        #expect(decoded.data.count == 255)
    }

    @Test("Decoding rejects a frame that is too short")
    func rejectsShortFrame() {
        #expect(throws: PacketDecodingError.self) {
            try NiimbotPacket.decode([0x55, 0x55, 0xDC])
        }
    }

    @Test("Decoding rejects a bad head")
    func rejectsBadHead() {
        #expect(throws: PacketDecodingError.self) {
            try NiimbotPacket.decode([0x56, 0x55, 0xDC, 0x01, 0x01, 0xDC, 0xAA, 0xAA])
        }
    }

    @Test("Decoding rejects a bad tail")
    func rejectsBadTail() {
        #expect(throws: PacketDecodingError.self) {
            try NiimbotPacket.decode([0x55, 0x55, 0xDC, 0x01, 0x01, 0xDC, 0xAA, 0xAB])
        }
    }

    @Test("Decoding rejects a length that does not match the frame")
    func rejectsLengthMismatch() {
        #expect(throws: PacketDecodingError.self) {
            try NiimbotPacket.decode([0x55, 0x55, 0xDC, 0x05, 0x01, 0xDC, 0xAA, 0xAA])
        }
    }

    @Test("Decoding rejects a wrong checksum")
    func rejectsChecksum() {
        #expect(throws: PacketDecodingError.self) {
            try NiimbotPacket.decode([0x55, 0x55, 0xDC, 0x01, 0x01, 0x00, 0xAA, 0xAA])
        }
    }

    @Test("Decoding errors describe what was wrong")
    func errorDescriptions() {
        let cases: [PacketDecodingError] = [
            .tooShort(got: 3, need: 7),
            .badHead([0x56, 0x55]),
            .badTail([0xAA, 0xAB]),
            .lengthMismatch(declared: 5, got: 8, expected: 12),
            .checksumMismatch(computed: 0xDC, stated: 0x00),
        ]
        for error in cases {
            #expect(!error.description.isEmpty)
        }
    }

    @Test("A packet names its command in its description")
    func description() {
        #expect(NiimbotPacket(request: .heartbeat).description.contains("heartbeat"))
        #expect(NiimbotPacket(response: .printEnd).description.contains("printEnd"))
        // An unrecognised byte falls back to hex rather than crashing.
        #expect(NiimbotPacket(command: 0x77, data: []).description.contains("0x77"))
    }

    @Test("Request and response views of the command byte agree with the raw value")
    func commandViews() {
        let request = NiimbotPacket(request: .printStart)
        #expect(request.requestCommand == .printStart)

        let response = NiimbotPacket(response: .printStart)
        #expect(response.responseCommand == .printStart)
    }
}

@Suite("Firmware CRC-32 packets")
struct CRC32PacketTests {
    @Test("A firmware frame carries a chunk number and a four-byte checksum")
    func encodesFrame() throws {
        let packet = NiimbotCRC32Packet(
            request: .firmwareChunk, chunkNumber: 0x0102, data: [0xAA, 0xBB]
        )
        let bytes = packet.encoded()

        #expect(Array(bytes.prefix(2)) == NiimbotPacket.head)
        #expect(bytes[2] == RequestCommand.firmwareChunk.rawValue)
        #expect(bytes[3] == 0x01)
        #expect(bytes[4] == 0x02)
        #expect(bytes[5] == 0x02)
        #expect(Array(bytes.suffix(2)) == NiimbotPacket.tail)
        #expect(bytes.count == NiimbotCRC32Packet.minimumEncodedSize + 2)
    }

    @Test("Encoding then decoding returns the same firmware frame")
    func roundTrip() throws {
        let packet = NiimbotCRC32Packet(
            request: .firmwareChunk, chunkNumber: 42, data: Array(0 ..< 32)
        )
        let decoded = try NiimbotCRC32Packet.decode(packet.encoded())
        #expect(decoded.chunkNumber == 42)
        #expect(decoded.data == Array(0 ..< 32))
        #expect(decoded.checksum == packet.checksum)
    }

    @Test("A corrupt firmware frame is rejected")
    func rejectsCorruption() {
        var bytes = NiimbotCRC32Packet(
            request: .firmwareChunk, chunkNumber: 1, data: [0x01, 0x02]
        ).encoded()
        bytes[6] ^= 0xFF
        #expect(throws: PacketDecodingError.self) {
            try NiimbotCRC32Packet.decode(bytes)
        }
    }

    @Test("A truncated firmware frame is rejected")
    func rejectsShort() {
        #expect(throws: PacketDecodingError.self) {
            try NiimbotCRC32Packet.decode([0x55, 0x55, 0x9B])
        }
    }
}

@Suite("Any-packet wrapper")
struct AnyPacketTests {
    @Test("The wrapper exposes command and data for either frame kind")
    func accessors() {
        let standard = AnyNiimbotPacket.standard(
            NiimbotPacket(response: .printEnd, data: [0x01])
        )
        #expect(standard.command == ResponseCommand.printEnd.rawValue)
        #expect(standard.data == [0x01])
        #expect(standard.standard != nil)
        #expect(standard.responseCommand == .printEnd)

        let firmware = AnyNiimbotPacket.crc32(
            NiimbotCRC32Packet(request: .firmwareChunk, chunkNumber: 0, data: [0x02])
        )
        #expect(firmware.data == [0x02])
        #expect(firmware.standard == nil)
    }
}
