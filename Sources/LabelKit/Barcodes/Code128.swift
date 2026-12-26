import Foundation

/// Code 128, including the automatic code-set switching that makes it compact.
///
/// The encoder picks between code sets B and C as it goes: a run of four or more
/// digits is cheaper in C, which packs two digits per symbol, and everything
/// else goes in B. That halves the width of a typical asset tag, which matters
/// on a 48 mm label where a full-width barcode leaves no room for the text.
///
/// Verified against `CICode128BarcodeGenerator` in the test suite, so this is a
/// second independent implementation agreeing with Apple's rather than an
/// unchecked transcription of a table.
public enum Code128 {
    /// Symbol widths, one entry per value 0…106.
    ///
    /// Each string gives the widths of six alternating elements starting with a
    /// bar, except the stop symbol, which has seven.
    static let patterns: [String] = [
        "212222", "222122", "222221", "121223", "121322", "131222", "122213", "122312",
        "132212", "221213", "221312", "231212", "112232", "122132", "122231", "113222",
        "123122", "123221", "223211", "221132", "221231", "213212", "223112", "312131",
        "311222", "321122", "321221", "312212", "322112", "322211", "212123", "212321",
        "232121", "111323", "131123", "131321", "112313", "132113", "132311", "211313",
        "231113", "231311", "112133", "112331", "132131", "113123", "113321", "133121",
        "313121", "211331", "231131", "213113", "213311", "213131", "311123", "311321",
        "331121", "312113", "312311", "332111", "314111", "221411", "431111", "111224",
        "111422", "121124", "121421", "141122", "141221", "112214", "112412", "122114",
        "122411", "142112", "142211", "241211", "221114", "413111", "241112", "134111",
        "111242", "121142", "121241", "114212", "124112", "124211", "411212", "421112",
        "421211", "212141", "214121", "412121", "111143", "111341", "131141", "114113",
        "114311", "411113", "411311", "113141", "114131", "311141", "411131", "211412",
        "211214", "211232", "2331112",
    ]

    static let startB = 104
    static let startC = 105
    static let stop = 106
    /// Switch to code set C from B.
    static let codeC = 99
    /// Switch to code set B from C.
    static let codeB = 100

    /// Quiet zone required either side: ten modules.
    public static let quietZoneModules = 10

    public static func encode(_ value: String) throws(BarcodeError) -> BarcodePattern {
        guard !value.isEmpty else { throw .empty }

        // Code set B covers ASCII 32…127. Anything outside cannot be encoded
        // without the extended-character escapes, which few scanners in a
        // classroom would decode anyway.
        for character in value {
            guard let ascii = character.asciiValue, ascii >= 32, ascii <= 127 else {
                throw .unsupportedCharacter(character, symbology: .code128)
            }
        }

        let values = symbolValues(for: Array(value))

        var checksum = values.first ?? startB
        for (index, symbol) in values.dropFirst().enumerated() {
            checksum += symbol * (index + 1)
        }
        checksum %= 103

        var modules: [Bool] = []
        for symbol in values + [checksum, stop] {
            modules.append(contentsOf: BarcodeEncoder.modules(fromWidths: patterns[symbol]))
        }

        return BarcodePattern(
            modules: modules,
            humanReadable: value,
            quietZoneModules: quietZoneModules
        )
    }

    /// Choose code sets and produce the symbol values, start code included.
    private static func symbolValues(for characters: [Character]) -> [Int] {
        var values: [Int] = []
        var index = 0
        // Starting in C pays off only when the leading digit run is long enough
        // to cover the start symbol itself: four digits, or two if that is the
        // entire value.
        var inCodeC = shouldUseCodeC(characters, from: 0, isStart: true)
        values.append(inCodeC ? startC : startB)

        while index < characters.count {
            if inCodeC {
                if index + 1 < characters.count,
                   let high = characters[index].wholeNumberValue,
                   let low = characters[index + 1].wholeNumberValue,
                   characters[index].isNumber, characters[index + 1].isNumber
                {
                    values.append(high * 10 + low)
                    index += 2
                    continue
                }
                values.append(codeB)
                inCodeC = false
                continue
            }

            if shouldUseCodeC(characters, from: index, isStart: false) {
                values.append(codeC)
                inCodeC = true
                continue
            }

            // Code set B value is ASCII minus 32.
            values.append(Int(characters[index].asciiValue ?? 32) - 32)
            index += 1
        }

        return values
    }

    /// Whether switching to code set C at `index` saves symbols.
    private static func shouldUseCodeC(_ characters: [Character], from index: Int, isStart: Bool) -> Bool {
        var run = 0
        var cursor = index
        while cursor < characters.count, characters[cursor].isASCII, characters[cursor].isNumber {
            run += 1
            cursor += 1
        }
        guard run >= 2 else { return false }
        // An even run that reaches the end, or any run of four or more, is worth
        // the switch symbol.
        if run % 2 != 0 { return run >= 5 }
        if isStart { return run >= 4 || cursor == characters.count }
        return run >= 4
    }
}
