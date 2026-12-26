import Foundation

// Byte-twiddling helpers shared across the protocol layer.
//
// The NIIMBOT wire format is big-endian throughout and hex dumps are the
// primary debugging tool for it, so both conversions live here rather than
// being open-coded at each site.

extension UInt16 {
    /// The two bytes of this value, most significant first.
    public var bigEndianBytes: [UInt8] {
        [UInt8(truncatingIfNeeded: self >> 8), UInt8(truncatingIfNeeded: self)]
    }

    /// Read a big-endian `UInt16` from the first two bytes of `bytes`.
    ///
    /// Missing bytes read as zero, which keeps truncated packets from trapping;
    /// callers that care validate the length first.
    public init(bigEndianBytes bytes: some Collection<UInt8>) {
        var value: UInt16 = 0
        for byte in bytes.prefix(2) { value = value << 8 | UInt16(byte) }
        self = value
    }
}

extension UInt32 {
    /// The four bytes of this value, most significant first.
    public var bigEndianBytes: [UInt8] {
        [
            UInt8(truncatingIfNeeded: self >> 24),
            UInt8(truncatingIfNeeded: self >> 16),
            UInt8(truncatingIfNeeded: self >> 8),
            UInt8(truncatingIfNeeded: self),
        ]
    }

    public init(bigEndianBytes bytes: some Collection<UInt8>) {
        var value: UInt32 = 0
        for byte in bytes.prefix(4) { value = value << 8 | UInt32(byte) }
        self = value
    }
}

extension UInt8 {
    /// Two lowercase hex digits, zero-padded.
    public func hexString() -> String {
        let digits = "0123456789abcdef"
        let hi = digits[digits.index(digits.startIndex, offsetBy: Int(self >> 4))]
        let lo = digits[digits.index(digits.startIndex, offsetBy: Int(self & 0x0F))]
        return "\(hi)\(lo)"
    }
}

extension Collection<UInt8> {
    /// A hex dump, e.g. `55 55 dc 01 01 dd aa aa`.
    public func hexString(separator: String = " ") -> String {
        map { $0.hexString() }.joined(separator: separator)
    }
}

extension Array where Element == UInt8 {
    /// Parse a hex string, ignoring any character that is not a hex digit.
    ///
    /// This accepts every shape a protocol capture arrives in — `55:55:dc`,
    /// `5555dc`, `55 55 dc` — because the alternative is a family of
    /// near-identical parsers in the tests and the diagnostics importer.
    /// An odd number of digits drops the trailing one.
    public init(hexString: String) {
        var bytes = [UInt8]()
        var pending: UInt8?
        for character in hexString.unicodeScalars {
            let nibble: UInt8
            switch character {
            case "0" ... "9": nibble = UInt8(character.value - 48)
            case "a" ... "f": nibble = UInt8(character.value - 87)
            case "A" ... "F": nibble = UInt8(character.value - 55)
            default: continue
            }
            if let high = pending {
                bytes.append(high << 4 | nibble)
                pending = nil
            } else {
                pending = nibble
            }
        }
        self = bytes
    }
}

/// CRC-32 (IEEE 802.3, reflected, `0xEDB88320`), used only by firmware packets.
public enum CRC32 {
    private static let table: [UInt32] = {
        (0 ..< 256).map { index -> UInt32 in
            var value = UInt32(index)
            for _ in 0 ..< 8 {
                value = value & 1 == 1 ? (value >> 1) ^ 0xEDB8_8320 : value >> 1
            }
            return value
        }
    }()

    public static func checksum(_ bytes: some Sequence<UInt8>) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc = (crc >> 8) ^ table[Int((crc ^ UInt32(byte)) & 0xFF)]
        }
        return crc ^ 0xFFFF_FFFF
    }
}
