import Foundation

/// A single NIIMBOT wire packet.
///
/// Every packet on the link has the same shape:
///
/// ```text
/// 0x55 0x55  CMD  LEN  DATA…  XOR  0xAA 0xAA
/// ```
///
/// `LEN` counts only `DATA`, and `XOR` is the exclusive-or of `CMD`, `LEN` and
/// every data byte. There is no sequence number and no length field wider than
/// one byte, so a packet carries at most 255 payload bytes.
///
/// A packet is an immutable value. ``NiimbotPacket/encoded()`` is total and
/// allocation-light; decoding is fallible and reports precisely which
/// structural expectation the bytes violated, because malformed frames are the
/// normal consequence of a dropped BLE notification rather than an exceptional
/// event.
public struct NiimbotPacket: Hashable, Sendable {
    /// Frame preamble.
    public static let head: [UInt8] = [0x55, 0x55]
    /// Frame terminator.
    public static let tail: [UInt8] = [0xAA, 0xAA]

    /// Smallest possible encoded size: head + cmd + len + checksum + tail.
    public static let minimumEncodedSize = 7

    /// Largest payload a single packet can carry, bounded by the one-byte length field.
    public static let maximumDataSize = 255

    /// The command byte. Requests and responses share the byte space, so this is
    /// stored raw and interpreted through ``requestCommand`` or ``responseCommand``.
    public let command: UInt8

    /// The payload, excluding framing and checksum.
    public let data: [UInt8]

    /// Response commands that satisfy a request sent as this packet.
    ///
    /// Empty means "any response", which is how the parser builds inbound packets.
    public let validResponses: [ResponseCommand]

    /// Whether the printer is expected to stay silent after receiving this packet.
    ///
    /// Bitmap rows are fire-and-forget: waiting for an acknowledgement per row
    /// would make a full-page print take minutes.
    public let isOneWay: Bool

    public init(
        command: UInt8,
        data: [UInt8] = [0x01],
        validResponses: [ResponseCommand] = [],
        isOneWay: Bool = false
    ) {
        self.command = command
        self.data = data
        self.validResponses = validResponses
        self.isOneWay = isOneWay
    }

    // Requests and responses share the command byte space, and several names
    // appear in both enums — `printStart` is 0x01 outbound and 0x02 inbound.
    // Separate argument labels keep `.printStart` from resolving to whichever
    // overload the compiler reaches first, which is a silent way to build
    // exactly the wrong packet.
    public init(
        request: RequestCommand,
        data: [UInt8] = [0x01],
        validResponses: [ResponseCommand] = [],
        isOneWay: Bool = false
    ) {
        self.init(
            command: request.rawValue,
            data: data,
            validResponses: validResponses,
            isOneWay: isOneWay
        )
    }

    public init(
        response: ResponseCommand,
        data: [UInt8] = [0x01]
    ) {
        self.init(command: response.rawValue, data: data)
    }

    /// The command interpreted as a request, if it names one.
    public var requestCommand: RequestCommand? { RequestCommand(rawValue: command) }

    /// The command interpreted as a response, if it names one.
    public var responseCommand: ResponseCommand? { ResponseCommand(rawValue: command) }

    /// Exclusive-or of the command byte, the length byte and the payload.
    public var checksum: UInt8 {
        var sum = command ^ UInt8(truncatingIfNeeded: data.count)
        for byte in data { sum ^= byte }
        return sum
    }

    /// Number of bytes ``encoded()`` will produce, ignoring the Connect prefix.
    public var encodedSize: Int { Self.minimumEncodedSize + data.count }

    /// The framed bytes, ready for the transport.
    ///
    /// `Connect` is the one command the firmware expects to arrive with a
    /// leading `0x03`. Nothing in the frame explains why; it is simply how the
    /// handshake is recognised, and omitting it makes the printer ignore the
    /// packet entirely.
    public func encoded() -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(encodedSize + 1)
        if command == RequestCommand.connect.rawValue {
            out.append(0x03)
        }
        out.append(contentsOf: Self.head)
        out.append(command)
        out.append(UInt8(truncatingIfNeeded: data.count))
        out.append(contentsOf: data)
        out.append(checksum)
        out.append(contentsOf: Self.tail)
        return out
    }

    /// Decode exactly one packet from `bytes`, which must contain one whole frame and nothing else.
    ///
    /// Use ``PacketParser`` for a byte stream; this is the single-frame case and
    /// treats trailing bytes as an error rather than silently ignoring them.
    public static func decode(_ bytes: [UInt8]) throws(PacketDecodingError) -> NiimbotPacket {
        guard bytes.count >= minimumEncodedSize else {
            throw .tooShort(got: bytes.count, need: minimumEncodedSize)
        }
        guard Array(bytes.prefix(2)) == head else {
            throw .badHead(Array(bytes.prefix(2)))
        }
        let command = bytes[2]
        let declaredLength = Int(bytes[3])
        let expected = minimumEncodedSize + declaredLength
        guard bytes.count == expected else {
            throw .lengthMismatch(declared: declaredLength, got: bytes.count, expected: expected)
        }
        guard Array(bytes.suffix(2)) == tail else {
            throw .badTail(Array(bytes.suffix(2)))
        }
        let data = Array(bytes[4 ..< (4 + declaredLength)])
        let packet = NiimbotPacket(command: command, data: data)
        let stated = bytes[4 + declaredLength]
        guard packet.checksum == stated else {
            throw .checksumMismatch(computed: packet.checksum, stated: stated)
        }
        return packet
    }
}

extension NiimbotPacket: CustomStringConvertible {
    public var description: String {
        let name = responseCommand.map(String.init(describing:))
            ?? requestCommand.map(String.init(describing:))
            ?? "0x\(String(command, radix: 16))"
        return "\(name)[\(data.hexString())]"
    }
}

/// Why a byte sequence could not be read as a packet.
///
/// The cases carry the observed and expected values because these errors show
/// up in the diagnostics log that users attach to bug reports, where "invalid
/// packet" alone would be useless.
public enum PacketDecodingError: Error, Hashable, Sendable {
    case tooShort(got: Int, need: Int)
    case badHead([UInt8])
    case badTail([UInt8])
    case lengthMismatch(declared: Int, got: Int, expected: Int)
    case checksumMismatch(computed: UInt8, stated: UInt8)
}

extension PacketDecodingError: CustomStringConvertible {
    public var description: String {
        switch self {
        case let .tooShort(got, need):
            "packet too short: \(got) bytes, need at least \(need)"
        case let .badHead(bytes):
            "bad packet head \(bytes.hexString()), expected 55 55"
        case let .badTail(bytes):
            "bad packet tail \(bytes.hexString()), expected aa aa"
        case let .lengthMismatch(declared, got, expected):
            "packet declares \(declared) data bytes so should be \(expected) bytes, got \(got)"
        case let .checksumMismatch(computed, stated):
            "checksum mismatch: computed \(computed.hexString()), packet states \(stated.hexString())"
        }
    }
}

/// A packet from the firmware-update exchange, which uses a different frame.
///
/// These carry a 16-bit chunk number and a CRC-32 rather than an XOR byte:
///
/// ```text
/// 0x55 0x55  CMD  CHUNK_HI CHUNK_LO  LEN  DATA…  CRC32  0xAA 0xAA
/// ```
///
/// They only appear during a firmware upload, which BetterNiim can parse and
/// log but deliberately never initiates — see `docs/PROTOCOL.md`.
public struct NiimbotCRC32Packet: Hashable, Sendable {
    public static let minimumEncodedSize = 12

    public let command: UInt8
    public let chunkNumber: UInt16
    public let data: [UInt8]

    public init(command: UInt8, chunkNumber: UInt16, data: [UInt8]) {
        self.command = command
        self.chunkNumber = chunkNumber
        self.data = data
    }

    public init(request: RequestCommand, chunkNumber: UInt16, data: [UInt8]) {
        self.init(command: request.rawValue, chunkNumber: chunkNumber, data: data)
    }

    /// CRC-32 over the command, chunk number, length byte and payload.
    public var checksum: UInt32 {
        var buffer = [UInt8]()
        buffer.reserveCapacity(4 + data.count)
        buffer.append(command)
        buffer.append(contentsOf: chunkNumber.bigEndianBytes)
        buffer.append(UInt8(truncatingIfNeeded: data.count))
        buffer.append(contentsOf: data)
        return CRC32.checksum(buffer)
    }

    public func encoded() -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(Self.minimumEncodedSize + data.count)
        out.append(contentsOf: NiimbotPacket.head)
        out.append(command)
        out.append(contentsOf: chunkNumber.bigEndianBytes)
        out.append(UInt8(truncatingIfNeeded: data.count))
        out.append(contentsOf: data)
        out.append(contentsOf: checksum.bigEndianBytes)
        out.append(contentsOf: NiimbotPacket.tail)
        return out
    }

    public static func decode(_ bytes: [UInt8]) throws(PacketDecodingError) -> NiimbotCRC32Packet {
        guard bytes.count >= minimumEncodedSize else {
            throw .tooShort(got: bytes.count, need: minimumEncodedSize)
        }
        guard Array(bytes.prefix(2)) == NiimbotPacket.head else {
            throw .badHead(Array(bytes.prefix(2)))
        }
        let command = bytes[2]
        let chunkNumber = UInt16(bytes[3]) << 8 | UInt16(bytes[4])
        let declaredLength = Int(bytes[5])
        let expected = minimumEncodedSize + declaredLength
        guard bytes.count == expected else {
            throw .lengthMismatch(declared: declaredLength, got: bytes.count, expected: expected)
        }
        guard Array(bytes.suffix(2)) == NiimbotPacket.tail else {
            throw .badTail(Array(bytes.suffix(2)))
        }
        let data = Array(bytes[6 ..< (6 + declaredLength)])
        let packet = NiimbotCRC32Packet(command: command, chunkNumber: chunkNumber, data: data)
        let stated = UInt32(bigEndianBytes: Array(bytes[(6 + declaredLength) ..< (10 + declaredLength)]))
        guard packet.checksum == stated else {
            throw .checksumMismatch(
                computed: UInt8(truncatingIfNeeded: packet.checksum),
                stated: UInt8(truncatingIfNeeded: stated)
            )
        }
        return packet
    }
}

/// Either kind of frame the printer can send.
public enum AnyNiimbotPacket: Hashable, Sendable {
    case standard(NiimbotPacket)
    case crc32(NiimbotCRC32Packet)

    public var command: UInt8 {
        switch self {
        case let .standard(packet): packet.command
        case let .crc32(packet): packet.command
        }
    }

    public var data: [UInt8] {
        switch self {
        case let .standard(packet): packet.data
        case let .crc32(packet): packet.data
        }
    }

    /// The standard packet, or `nil` for a firmware frame.
    public var standard: NiimbotPacket? {
        if case let .standard(packet) = self { return packet }
        return nil
    }

    public var responseCommand: ResponseCommand? { ResponseCommand(rawValue: command) }
}
