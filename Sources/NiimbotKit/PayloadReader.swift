import Foundation

/// A cursor over a packet payload.
///
/// Payload layouts vary by model and firmware, and the length is often the only
/// thing distinguishing two of them. Every read is therefore bounds-checked and
/// throws rather than trapping: a printer that answers with three bytes where
/// this build expected four is a device to report, not a crash to ship.
public struct PayloadReader: Sendable {
    private let bytes: [UInt8]
    private var offset: Int = 0

    public init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// Bytes not yet consumed.
    public var remaining: Int { bytes.count - offset }

    /// Whether `count` more bytes are available.
    public func canRead(_ count: Int) -> Bool { remaining >= count }

    public mutating func readUInt8() throws(PayloadReadError) -> UInt8 {
        try require(1)
        defer { offset += 1 }
        return bytes[offset]
    }

    public mutating func readUInt16() throws(PayloadReadError) -> UInt16 {
        try require(2)
        defer { offset += 2 }
        return UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }

    public mutating func readBytes(_ count: Int) throws(PayloadReadError) -> [UInt8] {
        try require(count)
        defer { offset += count }
        return Array(bytes[offset ..< (offset + count)])
    }

    /// Read a length-prefixed ASCII string: one length byte, then that many bytes.
    ///
    /// Used by the RFID payload for the roll's barcode and serial. Invalid UTF-8
    /// is decoded leniently rather than rejected, because a scuffed NFC read
    /// should not prevent the rest of the roll information from being shown.
    public mutating func readLengthPrefixedString() throws(PayloadReadError) -> String {
        let length = Int(try readUInt8())
        let raw = try readBytes(length)
        return String(decoding: raw, as: UTF8.self)
    }

    public mutating func skip(_ count: Int) throws(PayloadReadError) {
        try require(count)
        offset += count
    }

    /// All bytes from the cursor to the end.
    public mutating func readRest() -> [UInt8] {
        defer { offset = bytes.count }
        return Array(bytes[offset...])
    }

    private func require(_ count: Int) throws(PayloadReadError) {
        guard count >= 0 else { throw .negativeLength(count) }
        guard remaining >= count else {
            throw .outOfBounds(offset: offset, needed: count, available: remaining)
        }
    }
}

public enum PayloadReadError: Error, Hashable, Sendable {
    case outOfBounds(offset: Int, needed: Int, available: Int)
    case negativeLength(Int)
}

extension PayloadReadError: CustomStringConvertible {
    public var description: String {
        switch self {
        case let .outOfBounds(offset, needed, available):
            "payload truncated at offset \(offset): need \(needed) bytes, \(available) remain"
        case let .negativeLength(count):
            "negative read length \(count)"
        }
    }
}
