import Foundation

/// A linear barcode reduced to a run of equal-width modules.
///
/// `modules[i] == true` means "bar". Rendering is then a matter of scaling this
/// to the frame, which keeps every symbology's output exact: bar widths land on
/// whole dots or they do not scan, and that decision belongs in one place.
public struct BarcodePattern: Hashable, Sendable {
    public let modules: [Bool]
    /// The text printed beneath the bars, including any computed check digit.
    public let humanReadable: String
    /// Quiet-zone width in modules that the specification requires on each side.
    public let quietZoneModules: Int

    public init(modules: [Bool], humanReadable: String, quietZoneModules: Int) {
        self.modules = modules
        self.humanReadable = humanReadable
        self.quietZoneModules = quietZoneModules
    }

    /// Module count including both quiet zones.
    public var totalModules: Int { modules.count + quietZoneModules * 2 }

    /// The pattern with quiet zones as leading and trailing spaces.
    public func withQuietZones() -> [Bool] {
        Array(repeating: false, count: quietZoneModules)
            + modules
            + Array(repeating: false, count: quietZoneModules)
    }

    /// Render as `#` and `.`, for readable test failures.
    public func asciiRow() -> String {
        String(modules.map { $0 ? "#" : "." })
    }
}

/// Why a value cannot be encoded in a symbology.
public enum BarcodeError: Error, Hashable, Sendable {
    case empty
    case unsupportedCharacter(Character, symbology: BarcodeSymbology)
    case wrongLength(expected: Int, got: Int, symbology: BarcodeSymbology)
    case nonNumeric(symbology: BarcodeSymbology)
    case valueTooLong(maximum: Int, got: Int)
    /// Codabar needs a start and stop letter from A–D.
    case invalidCodabarDelimiters
}

extension BarcodeError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .empty:
            "the barcode has no value"
        case let .unsupportedCharacter(character, symbology):
            "\(symbology.displayName) cannot encode “\(character)”"
        case let .wrongLength(expected, got, symbology):
            "\(symbology.displayName) needs \(expected) digits, got \(got)"
        case let .nonNumeric(symbology):
            "\(symbology.displayName) accepts digits only"
        case let .valueTooLong(maximum, got):
            "value is \(got) characters; the maximum is \(maximum)"
        case .invalidCodabarDelimiters:
            "Codabar values must start and end with a letter from A to D"
        }
    }
}

/// Encodes values into ``BarcodePattern``s.
public enum BarcodeEncoder {
    public static func encode(
        _ value: String,
        symbology: BarcodeSymbology
    ) throws(BarcodeError) -> BarcodePattern {
        guard !value.isEmpty else { throw .empty }

        return switch symbology {
        case .code128: try Code128.encode(value)
        case .code39: try Code39.encode(value)
        case .ean13: try EANUPC.encodeEAN13(value)
        case .ean8: try EANUPC.encodeEAN8(value)
        case .upcA: try EANUPC.encodeUPCA(value)
        case .upcE: try EANUPC.encodeUPCE(value)
        case .interleaved2of5: try Interleaved2of5.encode(value, isITF14: false)
        case .itf14: try Interleaved2of5.encode(value, isITF14: true)
        case .codabar: try Codabar.encode(value)
        case .msiPlessey: try MSIPlessey.encode(value)
        }
    }

    /// Whether a value would encode, without building the pattern.
    ///
    /// Used by the editor to mark a field red as it is typed, rather than
    /// failing at print time when the class is already waiting.
    public static func validate(_ value: String, symbology: BarcodeSymbology) -> BarcodeError? {
        do {
            _ = try encode(value, symbology: symbology)
            return nil
        } catch {
            return error
        }
    }
}

// MARK: - Shared helpers

extension BarcodeEncoder {
    /// Expand a run-length digit string such as `"212222"` into modules,
    /// beginning with a bar.
    static func modules(fromWidths widths: String, startsWithBar: Bool = true) -> [Bool] {
        var result: [Bool] = []
        var isBar = startsWithBar
        for character in widths {
            let width = character.wholeNumberValue ?? 0
            result.append(contentsOf: Array(repeating: isBar, count: width))
            isBar.toggle()
        }
        return result
    }

    /// Expand a binary pattern string such as `"1101100"`, where `1` is a bar.
    static func modules(fromBinary binary: String) -> [Bool] {
        binary.map { $0 == "1" }
    }
}
