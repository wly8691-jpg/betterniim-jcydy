import Foundation

/// Code 39, the symbology most school asset-tag systems still expect.
///
/// Every character is nine elements — five bars and four spaces — of which
/// exactly three are wide. That invariant is checked in the test suite for all
/// 44 patterns, which catches a mistyped table entry without needing a scanner.
public enum Code39 {
    /// Character set, in the order the standard defines.
    public static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. $/+%")

    /// Twelve-module patterns, `1` for a bar module.
    static let patterns: [String] = [
        "101001101101", "110100101011", "101100101011", "110110010101", // 0-3
        "101001101011", "110100110101", "101100110101", "101001011011", // 4-7
        "110100101101", "101100101101", // 8-9
        "110101001011", "101101001011", "110110100101", "101011001011", // A-D
        "110101100101", "101101100101", "101010011011", "110101001101", // E-H
        "101101001101", "101011001101", "110101010011", "101101010011", // I-L
        "110110101001", "101011010011", "110101101001", "101101101001", // M-P
        "101010110011", "110101011001", "101101011001", "101011011001", // Q-T
        "110010101011", "100110101011", "110011010101", "100101101011", // U-X
        "110010110101", "100110110101", // Y-Z
        "100101011011", "110010101101", "100110101101", "100100100101", // - . space $
        "100100101001", "100101001001", "101001001001", // / + %
    ]

    /// The `*` delimiter that brackets every Code 39 symbol.
    static let delimiterPattern = "100101101101"

    /// Quiet zone: ten narrow modules.
    public static let quietZoneModules = 10

    /// Encode, upper-casing as the symbology has no lower case.
    ///
    /// - Parameter appendChecksum: add the optional modulo-43 check character.
    ///   Off by default, matching what asset-tag scanners are usually set to.
    public static func encode(
        _ value: String,
        appendChecksum: Bool = false
    ) throws(BarcodeError) -> BarcodePattern {
        let uppercased = value.uppercased()
        guard !uppercased.isEmpty else { throw .empty }

        var indices: [Int] = []
        for character in uppercased {
            guard let index = alphabet.firstIndex(of: character) else {
                throw .unsupportedCharacter(character, symbology: .code39)
            }
            indices.append(index)
        }

        var readable = uppercased
        if appendChecksum {
            let checksum = indices.reduce(0, +) % 43
            indices.append(checksum)
            readable.append(alphabet[checksum])
        }

        // Characters are separated by one narrow space, and the whole symbol is
        // bracketed by `*`.
        var modules: [Bool] = BarcodeEncoder.modules(fromBinary: delimiterPattern)
        for index in indices {
            modules.append(false)
            modules.append(contentsOf: BarcodeEncoder.modules(fromBinary: patterns[index]))
        }
        modules.append(false)
        modules.append(contentsOf: BarcodeEncoder.modules(fromBinary: delimiterPattern))

        return BarcodePattern(
            modules: modules,
            humanReadable: "*\(readable)*",
            quietZoneModules: quietZoneModules
        )
    }
}

/// Interleaved 2 of 5, and its fixed-length ITF-14 form used on shipping cases.
///
/// Digits are encoded in pairs, one in the bars and one in the spaces, which is
/// where the density comes from and why the payload must have an even number of
/// digits.
public enum Interleaved2of5 {
    /// Narrow/wide pattern per digit; `1` is wide.
    static let digitPatterns: [String] = [
        "00110", "10001", "01001", "11000", "00101",
        "10100", "01100", "00011", "10010", "01010",
    ]

    public static let quietZoneModules = 10

    public static func encode(
        _ value: String,
        isITF14: Bool
    ) throws(BarcodeError) -> BarcodePattern {
        let symbology: BarcodeSymbology = isITF14 ? .itf14 : .interleaved2of5
        let digits = value.filter(\.isNumber)
        guard digits.count == value.count else { throw .nonNumeric(symbology: symbology) }
        guard !digits.isEmpty else { throw .empty }

        var payload = Array(digits)

        if isITF14 {
            guard payload.count == 13 || payload.count == 14 else {
                throw .wrongLength(expected: 13, got: payload.count, symbology: symbology)
            }
            if payload.count == 13 {
                payload.append(gs1CheckDigit(Array(payload)))
            }
        } else if payload.count % 2 != 0 {
            // An odd payload is padded with a leading zero rather than rejected:
            // that is what every reference implementation does, and rejecting it
            // would make "123" an error for no reason the user could act on.
            payload.insert("0", at: 0)
        }

        var modules: [Bool] = []
        // Start: narrow bar, narrow space, narrow bar, narrow space.
        modules.append(contentsOf: [true, false, true, false])

        var index = 0
        while index + 1 < payload.count {
            let barPattern = digitPatterns[payload[index].wholeNumberValue ?? 0]
            let spacePattern = digitPatterns[payload[index + 1].wholeNumberValue ?? 0]
            for (bar, space) in zip(barPattern, spacePattern) {
                modules.append(contentsOf: Array(repeating: true, count: bar == "1" ? 3 : 1))
                modules.append(contentsOf: Array(repeating: false, count: space == "1" ? 3 : 1))
            }
            index += 2
        }

        // Stop: wide bar, narrow space, narrow bar.
        modules.append(contentsOf: [true, true, true, false, true])

        return BarcodePattern(
            modules: modules,
            humanReadable: String(payload),
            quietZoneModules: quietZoneModules
        )
    }

    /// The GS1 modulo-10 check digit, weighting from the right by 3 and 1.
    static func gs1CheckDigit(_ digits: [Character]) -> Character {
        var sum = 0
        for (offset, character) in digits.reversed().enumerated() {
            let value = character.wholeNumberValue ?? 0
            sum += offset % 2 == 0 ? value * 3 : value
        }
        return Character(String((10 - sum % 10) % 10))
    }
}

/// Codabar, still in use by libraries and blood banks.
///
/// The value carries its own delimiters: a letter from A to D at each end,
/// which some scanners transmit and some strip.
public enum Codabar {
    static let characters = Array("0123456789-$:/.+ABCD")

    /// Narrow/wide element patterns; `1` is wide. Seven elements each.
    ///
    /// The four delimiters were established by encoding each candidate and
    /// asking Vision which letter it read back, rather than transcribed: the
    /// published tables disagree with each other on their order, and three of
    /// four were wrong on the first attempt here. See docs/PROTOCOL.md.
    static let patterns: [String] = [
        "0000011", "0000110", "0001001", "1100000", "0010010", // 0-4
        "1000010", "0100001", "0100100", "0110000", "1001000", // 5-9
        "0001100", "0011000", "1000101", "1010001", "1000100", // - $ : / .
        "0011001", // +
        "0011010", "0101001", "0001011", "0001110", // A B C D
    ]

    public static let quietZoneModules = 10

    public static func encode(_ value: String) throws(BarcodeError) -> BarcodePattern {
        let uppercased = value.uppercased()
        guard uppercased.count >= 3 else { throw .invalidCodabarDelimiters }

        let start = uppercased.first!
        let stop = uppercased.last!
        guard "ABCD".contains(start), "ABCD".contains(stop) else {
            throw .invalidCodabarDelimiters
        }

        var modules: [Bool] = []
        for (offset, character) in uppercased.enumerated() {
            guard let index = characters.firstIndex(of: character) else {
                throw .unsupportedCharacter(character, symbology: .codabar)
            }
            // Only the first and last character may be a delimiter.
            let isDelimiter = "ABCD".contains(character)
            let isEnd = offset == 0 || offset == uppercased.count - 1
            guard isDelimiter == isEnd else {
                throw .unsupportedCharacter(character, symbology: .codabar)
            }

            if offset > 0 { modules.append(false) }
            var isBar = true
            for element in patterns[index] {
                let width = element == "1" ? 3 : 1
                modules.append(contentsOf: Array(repeating: isBar, count: width))
                isBar.toggle()
            }
        }

        return BarcodePattern(
            modules: modules,
            humanReadable: uppercased,
            quietZoneModules: quietZoneModules
        )
    }
}

/// MSI Plessey, found on shelf-edge labels in stockrooms.
public enum MSIPlessey {
    public static let quietZoneModules = 12

    public static func encode(
        _ value: String,
        appendChecksum: Bool = true
    ) throws(BarcodeError) -> BarcodePattern {
        let digits = value.filter(\.isNumber)
        guard digits.count == value.count else { throw .nonNumeric(symbology: .msiPlessey) }
        guard !digits.isEmpty else { throw .empty }

        var payload = Array(digits)
        if appendChecksum { payload.append(luhnCheckDigit(payload)) }

        // Start: bar, space.
        var modules: [Bool] = [true, false]

        for character in payload {
            let value = character.wholeNumberValue ?? 0
            // Each digit is four bits, most significant first; a 1 bit is a wide
            // bar followed by a narrow space, a 0 bit the reverse.
            for bit in (0 ..< 4).reversed() {
                if value & (1 << bit) != 0 {
                    modules.append(contentsOf: [true, true, false])
                } else {
                    modules.append(contentsOf: [true, false, false])
                }
            }
        }

        // Stop: bar, bar, space, bar.
        modules.append(contentsOf: [true, true, false, true])

        return BarcodePattern(
            modules: modules,
            humanReadable: String(payload),
            quietZoneModules: quietZoneModules
        )
    }

    /// Modulo-10 (Luhn) check digit, doubling every second digit from the right.
    static func luhnCheckDigit(_ digits: [Character]) -> Character {
        var doubled = ""
        var sum = 0
        for (offset, character) in digits.reversed().enumerated() {
            let value = character.wholeNumberValue ?? 0
            if offset % 2 == 0 {
                doubled.append(String(value * 2))
            } else {
                sum += value
            }
        }
        for character in doubled { sum += character.wholeNumberValue ?? 0 }
        return Character(String((10 - sum % 10) % 10))
    }
}
