import Foundation

/// The EAN and UPC family, which share one set of digit patterns.
///
/// These are the barcodes on the things in a classroom: library books, boxed
/// resources, the tuck-shop stock. All four members are the same construction
/// with different guard placement and parity rules, so they live together.
public enum EANUPC {
    /// Odd parity, used on the left half. Also called the L set.
    static let leftOdd: [String] = [
        "0001101", "0011001", "0010011", "0111101", "0100011",
        "0110001", "0101111", "0111011", "0110111", "0001011",
    ]

    /// Even parity, used on the left half when the leading digit calls for it.
    static let leftEven: [String] = [
        "0100111", "0110011", "0011011", "0100001", "0011101",
        "0111001", "0000101", "0010001", "0001001", "0010111",
    ]

    /// Right half, the bitwise complement of ``leftOdd``.
    static let right: [String] = [
        "1110010", "1100110", "1101100", "1000010", "1011100",
        "1001110", "1010000", "1000100", "1001000", "1110100",
    ]

    /// Which left-hand digits use even parity, selected by the leading digit.
    ///
    /// This is where EAN-13's thirteenth digit hides: it is never drawn as bars,
    /// only as the parity pattern of the six digits after it.
    static let parityByLeadingDigit: [String] = [
        "000000", "001011", "001101", "001110", "010011",
        "011001", "011100", "010101", "010110", "011010",
    ]

    static let normalGuard = "101"
    static let centreGuard = "01010"
    static let upcEEndGuard = "010101"

    /// Quiet zone: nine modules, the narrowest the specification allows.
    public static let quietZoneModules = 9

    // MARK: - EAN-13

    public static func encodeEAN13(_ value: String) throws(BarcodeError) -> BarcodePattern {
        let digits = try normalise(value, symbology: .ean13, lengths: [12, 13])
        let payload = digits.count == 12 ? digits + [checkDigit(digits)] : digits
        guard checkDigit(Array(payload.prefix(12))) == payload[12] else {
            // A 13-digit value whose own check digit is wrong is a typo, not a
            // request to overwrite it.
            throw .wrongLength(expected: 12, got: 13, symbology: .ean13)
        }

        let parity = parityByLeadingDigit[payload[0].wholeNumberValue ?? 0]
        var binary = normalGuard

        for (offset, digit) in payload[1 ... 6].enumerated() {
            let index = digit.wholeNumberValue ?? 0
            let isEven = Array(parity)[offset] == "1"
            binary += isEven ? leftEven[index] : leftOdd[index]
        }
        binary += centreGuard
        for digit in payload[7 ... 12] {
            binary += right[digit.wholeNumberValue ?? 0]
        }
        binary += normalGuard

        return BarcodePattern(
            modules: BarcodeEncoder.modules(fromBinary: binary),
            humanReadable: String(payload),
            quietZoneModules: quietZoneModules
        )
    }

    // MARK: - EAN-8

    public static func encodeEAN8(_ value: String) throws(BarcodeError) -> BarcodePattern {
        let digits = try normalise(value, symbology: .ean8, lengths: [7, 8])
        let payload = digits.count == 7 ? digits + [checkDigit(digits)] : digits

        var binary = normalGuard
        for digit in payload[0 ... 3] {
            binary += leftOdd[digit.wholeNumberValue ?? 0]
        }
        binary += centreGuard
        for digit in payload[4 ... 7] {
            binary += right[digit.wholeNumberValue ?? 0]
        }
        binary += normalGuard

        return BarcodePattern(
            modules: BarcodeEncoder.modules(fromBinary: binary),
            humanReadable: String(payload),
            quietZoneModules: quietZoneModules
        )
    }

    // MARK: - UPC-A

    public static func encodeUPCA(_ value: String) throws(BarcodeError) -> BarcodePattern {
        let digits = try normalise(value, symbology: .upcA, lengths: [11, 12])
        let payload = digits.count == 11 ? digits + [checkDigit(digits)] : digits

        var binary = normalGuard
        for digit in payload[0 ... 5] {
            binary += leftOdd[digit.wholeNumberValue ?? 0]
        }
        binary += centreGuard
        for digit in payload[6 ... 11] {
            binary += right[digit.wholeNumberValue ?? 0]
        }
        binary += normalGuard

        return BarcodePattern(
            modules: BarcodeEncoder.modules(fromBinary: binary),
            humanReadable: String(payload),
            quietZoneModules: quietZoneModules
        )
    }

    // MARK: - UPC-E

    /// The compressed six-digit form, for products too small for a UPC-A.
    ///
    /// The value is the number system digit (0 or 1) followed by six digits; the
    /// check digit is derived from the UPC-A this expands to, never given.
    public static func encodeUPCE(_ value: String) throws(BarcodeError) -> BarcodePattern {
        let digits = try normalise(value, symbology: .upcE, lengths: [7, 8])
        let numberSystem = digits[0].wholeNumberValue ?? 0
        guard numberSystem == 0 || numberSystem == 1 else {
            throw .unsupportedCharacter(digits[0], symbology: .upcE)
        }

        let body = Array(digits[1 ... 6])
        let expanded = expandToUPCA(numberSystem: numberSystem, body: body)
        let check = checkDigit(expanded)

        // Parity for the six drawn digits is chosen by the check digit, and
        // inverted when the number system is 1.
        let parity = Array(upcEParity[check.wholeNumberValue ?? 0])
        var binary = normalGuard
        for (offset, digit) in body.enumerated() {
            let index = digit.wholeNumberValue ?? 0
            var isEven = parity[offset] == "E"
            if numberSystem == 1 { isEven.toggle() }
            binary += isEven ? leftEven[index] : leftOdd[index]
        }
        binary += upcEEndGuard

        return BarcodePattern(
            modules: BarcodeEncoder.modules(fromBinary: binary),
            humanReadable: String(digits[0 ... 6]) + String(check),
            quietZoneModules: quietZoneModules
        )
    }

    /// Parity pattern per check digit, for number system 0.
    static let upcEParity: [String] = [
        "EEEOOO", "EEOEOO", "EEOOEO", "EEOOOE", "EOEEOO",
        "EOOEEO", "EOOOEE", "EOEOEO", "EOEOOE", "EOOEOE",
    ]

    /// Expand a UPC-E body to the eleven digits its check digit is computed over.
    static func expandToUPCA(numberSystem: Int, body: [Character]) -> [Character] {
        let system = Character(String(numberSystem))
        let last = body[5].wholeNumberValue ?? 0

        switch last {
        case 0, 1, 2:
            return [system, body[0], body[1], body[5], "0", "0", "0", "0", body[2], body[3], body[4]]
        case 3:
            return [system, body[0], body[1], body[2], "0", "0", "0", "0", "0", body[3], body[4]]
        case 4:
            return [system, body[0], body[1], body[2], body[3], "0", "0", "0", "0", "0", body[4]]
        default:
            return [system, body[0], body[1], body[2], body[3], body[4], "0", "0", "0", "0", body[5]]
        }
    }

    // MARK: - Shared

    /// The modulo-10 check digit, weighting alternate positions by three.
    ///
    /// The weighting runs from the right, which is why it is computed on the
    /// reversed digits: for an odd-length payload the first digit is weighted by
    /// one and for an even-length payload by three.
    public static func checkDigit(_ digits: [Character]) -> Character {
        var sum = 0
        for (offset, character) in digits.reversed().enumerated() {
            let value = character.wholeNumberValue ?? 0
            sum += offset % 2 == 0 ? value * 3 : value
        }
        return Character(String((10 - sum % 10) % 10))
    }

    private static func normalise(
        _ value: String,
        symbology: BarcodeSymbology,
        lengths: [Int]
    ) throws(BarcodeError) -> [Character] {
        // Accept the separators people paste from spreadsheets and scanners.
        let digits = Array(value.filter(\.isNumber))
        let stripped = value.filter { !$0.isWhitespace && $0 != "-" }
        guard digits.count == stripped.count else { throw .nonNumeric(symbology: symbology) }
        guard lengths.contains(digits.count) else {
            throw .wrongLength(
                expected: lengths.first ?? 0,
                got: digits.count,
                symbology: symbology
            )
        }
        return digits
    }
}
