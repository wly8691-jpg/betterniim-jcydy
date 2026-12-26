import Foundation

/// Reassembles packets from a byte stream that arrives in arbitrary chunks.
///
/// BLE hands over notifications of whatever size the controller chose, so a
/// packet can be split across two notifications and two packets can arrive in
/// one. This parser buffers whatever it cannot yet use and returns only whole,
/// checksum-valid packets.
///
/// It also resynchronises. A dropped notification leaves the buffer starting
/// mid-packet, and a parser that gave up there would need the printer to be
/// power-cycled to recover; instead it scans forward to the next `55 55` and
/// counts what it discarded so the diagnostics view can show link quality.
public struct PacketStreamParser: Sendable {
    /// Bytes held back because they do not yet form a whole packet.
    private var buffer: [UInt8] = []

    /// Total bytes discarded while resynchronising since the last ``reset()``.
    public private(set) var droppedByteCount: Int = 0

    /// Whole packets that failed their checksum since the last ``reset()``.
    public private(set) var corruptPacketCount: Int = 0

    /// Cap on buffered bytes before the parser assumes it is reading noise.
    ///
    /// The longest legitimate frame is 262 bytes, so anything beyond a few of
    /// those means the stream has desynchronised in a way scanning cannot fix.
    public static let maximumBufferSize = 4096

    public init() {}

    /// Feed newly received bytes and take whatever complete packets result.
    public mutating func append(_ bytes: some Sequence<UInt8>) -> [AnyNiimbotPacket] {
        buffer.append(contentsOf: bytes)
        if buffer.count > Self.maximumBufferSize {
            droppedByteCount += buffer.count - Self.maximumBufferSize
            buffer.removeFirst(buffer.count - Self.maximumBufferSize)
        }
        return drain()
    }

    /// Forget all buffered state. Call on disconnect.
    public mutating func reset() {
        buffer.removeAll(keepingCapacity: true)
        droppedByteCount = 0
        corruptPacketCount = 0
    }

    /// Bytes currently held back awaiting the rest of their packet.
    public var bufferedByteCount: Int { buffer.count }

    private mutating func drain() -> [AnyNiimbotPacket] {
        var packets: [AnyNiimbotPacket] = []

        while true {
            guard alignToHead() else { break }

            // Need at least the command byte to know which frame layout applies.
            guard buffer.count > 2 else { break }
            let command = buffer[2]
            let isFirmwareFrame = ResponseCommand.firmwareFrameCommands.contains(command)

            // Ordinary: 55 55 CMD LEN … XOR AA AA
            // Firmware: 55 55 CMD CHUNK_HI CHUNK_LO LEN … CRC32 AA AA
            let lengthOffset = isFirmwareFrame ? 5 : 3
            let checksumSize = isFirmwareFrame ? 4 : 1

            guard buffer.count > lengthOffset else { break }
            let declaredLength = Int(buffer[lengthOffset])
            let frameSize = lengthOffset + 1 + declaredLength + checksumSize + NiimbotPacket.tail.count

            guard buffer.count >= frameSize else { break }

            let frame = Array(buffer[0 ..< frameSize])
            guard Array(frame.suffix(2)) == NiimbotPacket.tail else {
                // The length byte pointed somewhere that is not a frame end, so
                // this `55 55` was payload rather than a header. Skip it and
                // look for the next one.
                discardBytes(1)
                continue
            }

            buffer.removeFirst(frameSize)

            do {
                if isFirmwareFrame {
                    packets.append(.crc32(try NiimbotCRC32Packet.decode(frame)))
                } else {
                    packets.append(.standard(try NiimbotPacket.decode(frame)))
                }
            } catch {
                // Well-framed but corrupt. Dropping just this frame keeps the
                // stream aligned for whatever follows.
                corruptPacketCount += 1
            }
        }

        return packets
    }

    /// Drop leading bytes until the buffer starts with a frame header.
    ///
    /// Returns `false` when no header is present, in which case at most one
    /// trailing byte is kept: a `0x55` that may be the first half of a header
    /// split across two notifications.
    private mutating func alignToHead() -> Bool {
        if buffer.count >= 2, buffer[0] == 0x55, buffer[1] == 0x55 { return true }

        var index = 0
        while index + 1 < buffer.count {
            if buffer[index] == 0x55, buffer[index + 1] == 0x55 {
                discardBytes(index)
                return true
            }
            index += 1
        }

        // No header anywhere. Keep a trailing 0x55 in case its partner is next.
        if let last = buffer.last, last == 0x55 {
            discardBytes(buffer.count - 1)
        } else {
            discardBytes(buffer.count)
        }
        return false
    }

    private mutating func discardBytes(_ count: Int) {
        guard count > 0 else { return }
        droppedByteCount += count
        buffer.removeFirst(count)
    }
}
