import CoreGraphics
import Foundation
import Testing
import Vision

@testable import LabelKit

/// Renders a module pattern to an image a scanner can read.
private enum BarcodeImageRenderer {
    static func image(
        for pattern: BarcodePattern,
        modulePixels: Int = 4,
        heightPixels: Int = 160
    ) -> CGImage? {
        let modules = pattern.withQuietZones()
        let width = modules.count * modulePixels
        guard width > 0 else { return nil }

        var pixels = [UInt8](repeating: 255, count: width * heightPixels)
        for (index, isBar) in modules.enumerated() where isBar {
            for x in (index * modulePixels) ..< ((index + 1) * modulePixels) {
                for y in 0 ..< heightPixels {
                    pixels[y * width + x] = 0
                }
            }
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.linearGray),
              let provider = CGDataProvider(data: Data(pixels) as CFData)
        else { return nil }

        return CGImage(
            width: width,
            height: heightPixels,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    /// Decode with Vision, returning every payload it found.
    static func decode(_ image: CGImage) -> [(symbology: String, payload: String)] {
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return [] }
        return (request.results ?? []).compactMap { observation in
            guard let payload = observation.payloadStringValue else { return nil }
            return (observation.symbology.rawValue, payload)
        }
    }
}

/// Structural checks that hold for every symbology, plus a decode of every one
/// through Vision.
///
/// The decode is the point. A barcode table transcribed slightly wrong still
/// *looks* like a barcode and still passes any test written against the same
/// table; only an independent reader proves it carries the value it claims to.
@Suite("Barcodes")
struct BarcodeTests {
    // MARK: - Structure

    @Test("Every Code 39 pattern is nine elements with exactly three wide")
    func code39PatternsAreWellFormed() {
        // The defining invariant of the symbology. A mistyped table entry breaks
        // it, which is what makes this worth asserting over all 44 patterns.
        let all = Code39.patterns + [Code39.delimiterPattern]
        for pattern in all {
            #expect(pattern.count == 12, "\(pattern) is not 12 modules")
            #expect(pattern.first == "1", "\(pattern) must start with a bar")
            #expect(pattern.last == "1", "\(pattern) must end with a bar")

            var runs: [Int] = []
            var current = pattern.first
            var length = 0
            for character in pattern {
                if character == current {
                    length += 1
                } else {
                    runs.append(length)
                    current = character
                    length = 1
                }
            }
            runs.append(length)

            #expect(runs.count == 9, "\(pattern) has \(runs.count) elements, not 9")
            #expect(runs.allSatisfy { $0 == 1 || $0 == 2 }, "\(pattern) has an element that is neither narrow nor wide")
            #expect(runs.filter { $0 == 2 }.count == 3, "\(pattern) does not have exactly three wide elements")
        }
    }

    @Test("Code 39 patterns are all distinct")
    func code39PatternsAreDistinct() {
        #expect(Set(Code39.patterns).count == Code39.patterns.count)
        #expect(!Code39.patterns.contains(Code39.delimiterPattern))
        #expect(Code39.alphabet.count == Code39.patterns.count)
    }

    @Test("Every Code 128 symbol is eleven modules, and the stop is thirteen")
    func code128PatternsAreWellFormed() {
        for (index, pattern) in Code128.patterns.enumerated() {
            let total = pattern.compactMap(\.wholeNumberValue).reduce(0, +)
            if index == Code128.stop {
                #expect(pattern.count == 7, "the stop symbol has seven elements")
                #expect(total == 13, "the stop symbol is 13 modules")
            } else {
                #expect(pattern.count == 6, "symbol \(index) should have six elements")
                #expect(total == 11, "symbol \(index) should be 11 modules, was \(total)")
            }
        }
        #expect(Code128.patterns.count == 107)
    }

    @Test("Every EAN digit pattern is seven modules")
    func eanPatternsAreWellFormed() {
        for table in [EANUPC.leftOdd, EANUPC.leftEven, EANUPC.right] {
            #expect(table.count == 10)
            for pattern in table { #expect(pattern.count == 7) }
        }
        // The right-hand set is the bitwise complement of the left-odd set.
        for (odd, right) in zip(EANUPC.leftOdd, EANUPC.right) {
            let complement = String(odd.map { $0 == "1" ? "0" : "1" })
            #expect(complement == right)
        }
    }

    @Test("An EAN-13 symbol is always 95 modules")
    func ean13Length() throws {
        let pattern = try EANUPC.encodeEAN13("590123412345")
        #expect(pattern.modules.count == 95)
    }

    @Test("A UPC-E symbol is always 51 modules")
    func upcELength() throws {
        let pattern = try EANUPC.encodeUPCE("0123456")
        #expect(pattern.modules.count == 51)
    }

    // MARK: - Check digits

    @Test("EAN check digits match the published examples")
    func checkDigits() {
        // Worked examples from the GS1 specification.
        #expect(EANUPC.checkDigit(Array("590123412345")) == "7")
        #expect(EANUPC.checkDigit(Array("400638133393")) == "1")
        #expect(EANUPC.checkDigit(Array("03600029145")) == "2")
    }

    @Test("A supplied EAN-13 check digit must be the right one")
    func rejectsWrongCheckDigit() {
        #expect(throws: BarcodeError.self) {
            try EANUPC.encodeEAN13("5901234123458")
        }
        #expect(throws: Never.self) {
            try EANUPC.encodeEAN13("5901234123457")
        }
    }

    @Test("The human-readable line carries the computed check digit")
    func humanReadableIncludesCheckDigit() throws {
        #expect(try EANUPC.encodeEAN13("590123412345").humanReadable == "5901234123457")
        #expect(try EANUPC.encodeUPCA("03600029145").humanReadable == "036000291452")
    }

    @Test("ITF-14 computes its own fourteenth digit")
    func itf14CheckDigit() throws {
        let pattern = try Interleaved2of5.encode("1234567890123", isITF14: true)
        #expect(pattern.humanReadable.count == 14)
        #expect(pattern.humanReadable.hasPrefix("1234567890123"))
    }

    // MARK: - Validation

    @Test("Values that cannot be encoded are refused with a reason")
    func validation() {
        #expect(BarcodeEncoder.validate("", symbology: .code128) != nil)
        #expect(BarcodeEncoder.validate("ABC", symbology: .ean13) != nil)
        #expect(BarcodeEncoder.validate("12345", symbology: .ean13) != nil)
        #expect(BarcodeEncoder.validate("HELLO!", symbology: .code39) != nil)
        #expect(BarcodeEncoder.validate("12345", symbology: .codabar) != nil)
        #expect(BarcodeEncoder.validate("A12345A", symbology: .codabar) == nil)
        #expect(BarcodeEncoder.validate("BN-0042", symbology: .code128) == nil)
        #expect(BarcodeEncoder.validate("HELLO", symbology: .code39) == nil)
    }

    @Test("Every error case describes itself")
    func errorDescriptions() {
        let errors: [BarcodeError] = [
            .empty,
            .unsupportedCharacter("é", symbology: .code39),
            .wrongLength(expected: 12, got: 5, symbology: .ean13),
            .nonNumeric(symbology: .ean13),
            .valueTooLong(maximum: 80, got: 100),
            .invalidCodabarDelimiters,
        ]
        for error in errors { #expect(!error.description.isEmpty) }
    }

    @Test("Code 39 upper-cases rather than refusing lower case")
    func code39UpperCases() throws {
        let lower = try Code39.encode("abc")
        let upper = try Code39.encode("ABC")
        #expect(lower.modules == upper.modules)
        #expect(lower.humanReadable == "*ABC*")
    }

    @Test("Code 128 switches to the numeric code set for long digit runs")
    func code128UsesNumericSet() throws {
        // Twelve digits pack two per symbol, so the symbol is far shorter than
        // the same value encoded one character at a time.
        let numeric = try Code128.encode("123456789012")
        let textual = try Code128.encode("ABCDEFGHIJKL")
        #expect(
            numeric.modules.count < textual.modules.count,
            "the numeric code set should roughly halve the width"
        )
    }

    @Test("Every symbology declares its own length and character rules")
    func symbologyMetadata() {
        #expect(LabelKit.BarcodeSymbology.ean13.requiredDigitCount == 12)
        #expect(LabelKit.BarcodeSymbology.ean13.isNumericOnly)
        #expect(!LabelKit.BarcodeSymbology.code128.isNumericOnly)
        #expect(LabelKit.BarcodeSymbology.code128.requiredDigitCount == nil)
        for symbology in LabelKit.BarcodeSymbology.allCases {
            #expect(!symbology.displayName.isEmpty)
        }
    }

    @Test("Quiet zones are added on both sides")
    func quietZones() throws {
        let pattern = try Code128.encode("TEST")
        let padded = pattern.withQuietZones()
        #expect(padded.count == pattern.modules.count + pattern.quietZoneModules * 2)
        #expect(padded.prefix(pattern.quietZoneModules).allSatisfy { !$0 })
        #expect(padded.suffix(pattern.quietZoneModules).allSatisfy { !$0 })
        #expect(pattern.totalModules == padded.count)
        #expect(!pattern.asciiRow().isEmpty)
    }

    // MARK: - Round trip through an independent reader

    @Test(
        "Every symbology decodes back to its value under Vision",
        arguments: [
            (LabelKit.BarcodeSymbology.code128, "BN-0042", "VNBarcodeSymbologyCode128"),
            (.code128, "Reading Corner 3", "VNBarcodeSymbologyCode128"),
            (.code128, "123456789012", "VNBarcodeSymbologyCode128"),
            (.code39, "ASSET 1234", "VNBarcodeSymbologyCode39"),
            (.code39, "BN-42", "VNBarcodeSymbologyCode39"),
            (.ean13, "5901234123457", "VNBarcodeSymbologyEAN13"),
            (.ean8, "96385074", "VNBarcodeSymbologyEAN8"),
            (.upcA, "036000291452", "VNBarcodeSymbologyUPCE"),
            (.interleaved2of5, "12345670", "VNBarcodeSymbologyI2of5"),
            (.itf14, "12345678901231", "VNBarcodeSymbologyITF14"),
            (.codabar, "A12345B", "VNBarcodeSymbologyCodabar"),
            (.codabar, "C9876D", "VNBarcodeSymbologyCodabar"),
            (.codabar, "A1234A", "VNBarcodeSymbologyCodabar"),
        ]
    )
    func decodesUnderVision(
        symbology: LabelKit.BarcodeSymbology,
        value: String,
        expectedVisionSymbology: String
    ) throws {
        let pattern = try BarcodeEncoder.encode(value, symbology: symbology)
        let image = try #require(BarcodeImageRenderer.image(for: pattern))
        let results = BarcodeImageRenderer.decode(image)

        #expect(!results.isEmpty, "\(symbology.displayName) “\(value)” did not scan at all")

        // Vision reports the payload with any check digit included, and strips
        // the Code 39 delimiters, so compare against the human-readable line.
        let expected = pattern.humanReadable.replacingOccurrences(of: "*", with: "")
        // A UPC-A is an EAN-13 with a leading zero, and Vision reports the
        // thirteen-digit form. Both spellings are the same barcode.
        let matched = results.contains { result in
            result.payload == expected
                || result.payload == value
                || result.payload == "0" + expected
        }
        let detail = "\(symbology.displayName) “\(value)” decoded as "
            + "\(results.map(\.payload)) (expected \(expected))"
        #expect(matched, Comment(rawValue: detail))
    }

    @Test("MSI Plessey produces a stable, well-formed pattern")
    func msiPlessey() throws {
        // Vision does not read MSI, so this is asserted structurally: the
        // symbology is offered for stockroom shelf labels, and the check digit
        // and framing are what a reader needs.
        let pattern = try MSIPlessey.encode("1234")
        #expect(pattern.humanReadable == "12344", "the Luhn check digit is appended")
        #expect(pattern.modules.prefix(2) == [true, false], "start is bar, space")
        #expect(pattern.modules.suffix(4) == [true, true, false, true], "stop is bar bar space bar")
        // Two elements per bit, four bits per digit, plus start and stop.
        #expect(pattern.modules.count == 2 + 5 * 4 * 3 + 4)
    }

    @Test("The Luhn check digit matches worked examples")
    func luhn() {
        // 1234: odd-position digits 2 and 4 doubled give 4 and 8, summing to 12;
        // the remaining 1 and 3 give 4; 16 needs 4 more to reach a multiple of ten.
        #expect(MSIPlessey.luhnCheckDigit(Array("1234")) == "4")
        #expect(MSIPlessey.luhnCheckDigit(Array("9")) == "1")
    }

    @Test("An odd-length Interleaved 2 of 5 value is padded rather than refused")
    func i2of5Padding() throws {
        let pattern = try Interleaved2of5.encode("123", isITF14: false)
        #expect(pattern.humanReadable == "0123")
    }
}

@Suite("QR codes")
struct QRCodeTests {
    @Test("A QR code decodes back to its payload under Vision")
    func decodesUnderVision() throws {
        for value in ["https://slop.place", "Reading Corner", "12345"] {
            let matrix = try QRCodeGenerator.generate(value, correctionLevel: .medium)
            let padded = matrix.withQuietZone(4)

            let scale = 6
            let side = padded.size * scale
            var pixels = [UInt8](repeating: 255, count: side * side)
            for y in 0 ..< padded.size {
                for x in 0 ..< padded.size where padded[x, y] {
                    for sy in 0 ..< scale {
                        for sx in 0 ..< scale {
                            pixels[(y * scale + sy) * side + x * scale + sx] = 0
                        }
                    }
                }
            }

            let colorSpace = try #require(CGColorSpace(name: CGColorSpace.linearGray))
            let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
            let image = try #require(
                CGImage(
                    width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8,
                    bytesPerRow: side, space: colorSpace,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                    provider: provider, decode: nil, shouldInterpolate: false,
                    intent: .defaultIntent
                )
            )

            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            let payloads = (request.results ?? []).compactMap(\.payloadStringValue)
            #expect(payloads.contains(value), "“\(value)” decoded as \(payloads)")
        }
    }

    @Test("A generated matrix is square and has its quiet zone trimmed")
    func matrixShape() throws {
        let matrix = try QRCodeGenerator.generate("BetterNiim")
        #expect(matrix.size >= 21, "the smallest QR version is 21 modules")
        #expect(matrix.modules.count == matrix.size * matrix.size)

        // Trimming means at least one module on each edge is dark.
        let hasDarkEdge = (0 ..< matrix.size).contains { matrix[$0, 0] }
            && (0 ..< matrix.size).contains { matrix[0, $0] }
        #expect(hasDarkEdge, "the quiet zone should already be removed")
    }

    @Test("The finder patterns sit in three corners")
    func finderPatterns() throws {
        let matrix = try QRCodeGenerator.generate("BetterNiim")
        // A finder is a 7x7 block whose outer ring is dark and whose centre 3x3
        // is dark, present at three corners but never the fourth.
        func isFinder(originX: Int, originY: Int) -> Bool {
            matrix[originX, originY] && matrix[originX + 6, originY]
                && matrix[originX, originY + 6] && matrix[originX + 3, originY + 3]
                && !matrix[originX + 1, originY + 1]
        }
        #expect(isFinder(originX: 0, originY: 0))
        #expect(isFinder(originX: matrix.size - 7, originY: 0))
        #expect(isFinder(originX: 0, originY: matrix.size - 7))
    }

    @Test("A quiet zone can be added back at any width")
    func quietZone() throws {
        let matrix = try QRCodeGenerator.generate("x")
        let padded = matrix.withQuietZone(3)
        #expect(padded.size == matrix.size + 6)
        #expect((0 ..< padded.size).allSatisfy { !padded[$0, 0] })
        #expect(matrix.withQuietZone(0).size == matrix.size)
    }

    @Test("Stronger error correction makes a larger symbol")
    func correctionLevels() throws {
        let low = try QRCodeGenerator.generate("BetterNiim label printing", correctionLevel: .low)
        let high = try QRCodeGenerator.generate("BetterNiim label printing", correctionLevel: .high)
        #expect(high.size >= low.size)

        for level in QRCorrectionLevel.allCases {
            #expect(level.recoveryFraction > 0)
        }
    }

    @Test("An empty or oversized value is refused")
    func rejectsBadValues() {
        #expect(throws: QRCodeGenerator.QRError.self) { try QRCodeGenerator.generate("") }
        #expect(throws: QRCodeGenerator.QRError.self) {
            try QRCodeGenerator.generate(String(repeating: "x", count: 5000))
        }
    }

    @Test("A matrix reads as ASCII for legible test output")
    func ascii() throws {
        let matrix = try QRCodeGenerator.generate("x")
        let rows = matrix.asciiRows()
        #expect(rows.count == matrix.size)
        #expect(rows.allSatisfy { $0.count == matrix.size })
    }

    @Test("A matrix of the wrong size is refused")
    func rejectsBadMatrix() {
        #expect(QRMatrix(size: 3, modules: [true]) == nil)
        #expect(QRMatrix(size: 0, modules: []) == nil)
    }
}
