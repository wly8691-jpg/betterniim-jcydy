import Foundation

/// How ink is applied to a shape.
public enum FillStyle: String, Codable, Hashable, Sendable, CaseIterable {
    /// No ink.
    case none
    /// Solid black.
    case solid
    /// A 50% checkerboard, which on a thermal head reads as mid grey.
    case halftone50
    /// A 25% dot pattern.
    case halftone25
    /// A 75% dot pattern.
    case halftone75
    case diagonalStripes
    case horizontalStripes
    case verticalStripes
    case crosshatch

    /// Approximate ink coverage, used to warn about heavy prints.
    public var coverage: Double {
        switch self {
        case .none: 0
        case .solid: 1
        case .halftone50: 0.5
        case .halftone25: 0.25
        case .halftone75: 0.75
        case .diagonalStripes, .horizontalStripes, .verticalStripes: 0.35
        case .crosshatch: 0.55
        }
    }
}

/// The outline of a shape.
public struct StrokeStyle: Codable, Hashable, Sendable {
    /// Line width in millimetres. Zero means no stroke.
    public var width: Double
    public var dashPattern: [Double]
    public var cornerRadius: Double

    public init(width: Double = 0.4, dashPattern: [Double] = [], cornerRadius: Double = 0) {
        self.width = width
        self.dashPattern = dashPattern
        self.cornerRadius = cornerRadius
    }

    public static let none = StrokeStyle(width: 0)
    public static let hairline = StrokeStyle(width: 0.2)
    public static let regular = StrokeStyle(width: 0.4)
    public static let bold = StrokeStyle(width: 0.8)
    public static let dashed = StrokeStyle(width: 0.4, dashPattern: [1.5, 1.0])
    public static let dotted = StrokeStyle(width: 0.4, dashPattern: [0.4, 0.8])
    /// A cut guide: dashed, hairline, and rounded.
    public static let cutLine = StrokeStyle(width: 0.25, dashPattern: [1.0, 1.0], cornerRadius: 1.0)
}

/// Text content, including the variable-data placeholders that drive batches.
public struct TextContent: Codable, Hashable, Sendable {
    /// The text, which may contain `{{field}}` placeholders.
    public var string: String
    /// A bundled font's identifier, or `nil` for the document default.
    public var fontIdentifier: String?
    /// Point size at 72 points per inch, or `nil` to size automatically.
    public var fontSize: Double?
    public var isBold: Bool
    public var isItalic: Bool
    public var isUnderlined: Bool
    public var isStruckThrough: Bool
    public var horizontalAlignment: HorizontalAlignment
    public var verticalAlignment: VerticalAlignment
    /// Multiplier on the font's natural line height.
    public var lineSpacing: Double
    /// Extra space between characters, in millimetres.
    public var letterSpacing: Double
    /// Shrink to fit the frame rather than overflowing it.
    public var autoShrink: Bool
    /// Smallest size `autoShrink` may reach, in points.
    public var minimumFontSize: Double
    /// Print white on a black field.
    public var isInverted: Bool
    /// Rotate the text within its own frame, in degrees.
    public var textRotation: Double
    /// Force upper case, which several label conventions expect.
    public var isUppercased: Bool
    /// Wrap at the frame width rather than running on.
    public var wraps: Bool

    public init(
        string: String,
        fontIdentifier: String? = nil,
        fontSize: Double? = nil,
        isBold: Bool = false,
        isItalic: Bool = false,
        isUnderlined: Bool = false,
        isStruckThrough: Bool = false,
        horizontalAlignment: HorizontalAlignment = .center,
        verticalAlignment: VerticalAlignment = .middle,
        lineSpacing: Double = 1.0,
        letterSpacing: Double = 0,
        autoShrink: Bool = true,
        minimumFontSize: Double = 5,
        isInverted: Bool = false,
        textRotation: Double = 0,
        isUppercased: Bool = false,
        wraps: Bool = true
    ) {
        self.string = string
        self.fontIdentifier = fontIdentifier
        self.fontSize = fontSize
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderlined = isUnderlined
        self.isStruckThrough = isStruckThrough
        self.horizontalAlignment = horizontalAlignment
        self.verticalAlignment = verticalAlignment
        self.lineSpacing = lineSpacing
        self.letterSpacing = letterSpacing
        self.autoShrink = autoShrink
        self.minimumFontSize = minimumFontSize
        self.isInverted = isInverted
        self.textRotation = textRotation
        self.isUppercased = isUppercased
        self.wraps = wraps
    }
}

/// The symbologies BetterNiim can produce.
///
/// The linear ones are implemented from their specifications in
/// `Sources/LabelKit/Barcodes` rather than delegated, so that check digits,
/// quiet zones and the human-readable line behave identically on every
/// platform and can be verified against published test vectors.
public enum BarcodeSymbology: String, Codable, Hashable, Sendable, CaseIterable {
    case code128
    case code39
    case ean13
    case ean8
    case upcA
    case upcE
    case interleaved2of5
    case codabar
    case msiPlessey
    case itf14

    /// Whether the payload may contain any character or only digits.
    public var isNumericOnly: Bool {
        switch self {
        case .ean13, .ean8, .upcA, .upcE, .interleaved2of5, .msiPlessey, .itf14: true
        default: false
        }
    }

    /// Exact payload length required, if the symbology fixes one.
    public var requiredDigitCount: Int? {
        switch self {
        case .ean13: 12
        case .ean8: 7
        case .upcA: 11
        case .upcE: 7
        case .itf14: 13
        default: nil
        }
    }

    public var displayName: String {
        switch self {
        case .code128: "Code 128"
        case .code39: "Code 39"
        case .ean13: "EAN-13"
        case .ean8: "EAN-8"
        case .upcA: "UPC-A"
        case .upcE: "UPC-E"
        case .interleaved2of5: "Interleaved 2 of 5"
        case .codabar: "Codabar"
        case .msiPlessey: "MSI Plessey"
        case .itf14: "ITF-14"
        }
    }
}

/// A linear barcode.
public struct BarcodeContent: Codable, Hashable, Sendable {
    public var value: String
    public var symbology: BarcodeSymbology
    /// Print the value beneath the bars.
    public var showsText: Bool
    public var textFontSize: Double
    /// Height of the bars as a fraction of the frame.
    public var barHeightFraction: Double
    /// Leave the required quiet zone. Turning this off is almost always a mistake.
    public var includesQuietZone: Bool

    public init(
        value: String,
        symbology: BarcodeSymbology = .code128,
        showsText: Bool = true,
        textFontSize: Double = 7,
        barHeightFraction: Double = 0.75,
        includesQuietZone: Bool = true
    ) {
        self.value = value
        self.symbology = symbology
        self.showsText = showsText
        self.textFontSize = textFontSize
        self.barHeightFraction = barHeightFraction
        self.includesQuietZone = includesQuietZone
    }
}

/// Error-correction strength for a QR code.
public enum QRCorrectionLevel: String, Codable, Hashable, Sendable, CaseIterable {
    case low = "L"
    case medium = "M"
    case quartile = "Q"
    case high = "H"

    /// Roughly how much of the code can be obscured and still scan.
    public var recoveryFraction: Double {
        switch self {
        case .low: 0.07
        case .medium: 0.15
        case .quartile: 0.25
        case .high: 0.30
        }
    }
}

/// A QR code.
public struct QRContent: Codable, Hashable, Sendable {
    public var value: String
    public var correctionLevel: QRCorrectionLevel
    /// Blank margin around the code, in modules.
    public var quietZoneModules: Int

    public init(
        value: String,
        correctionLevel: QRCorrectionLevel = .medium,
        quietZoneModules: Int = 2
    ) {
        self.value = value
        self.correctionLevel = correctionLevel
        self.quietZoneModules = quietZoneModules
    }
}

/// A drawing from the bundled catalogue, or an SF Symbol.
public struct SymbolContent: Codable, Hashable, Sendable {
    /// Catalogue identifier, e.g. `phosphor/book-open` or `sf/star.fill`.
    public var identifier: String
    /// Fill the shape rather than stroking its outline.
    public var isFilled: Bool
    /// Stroke weight in millimetres, when not filled.
    public var strokeWidth: Double
    /// Keep the drawing's own proportions.
    public var preservesAspectRatio: Bool

    public init(
        identifier: String,
        isFilled: Bool = true,
        strokeWidth: Double = 0.5,
        preservesAspectRatio: Bool = true
    ) {
        self.identifier = identifier
        self.isFilled = isFilled
        self.strokeWidth = strokeWidth
        self.preservesAspectRatio = preservesAspectRatio
    }
}

/// How a photograph is reduced to one bit.
public enum DitherMode: String, Codable, Hashable, Sendable, CaseIterable {
    /// Everything darker than the threshold becomes ink. Best for line art and text.
    case threshold
    /// Error diffusion. The best general-purpose choice for photographs.
    case floydSteinberg
    /// Error diffusion with a lighter touch; cleaner on small labels.
    case atkinson
    /// Ordered 8×8 dithering. Prints as a regular texture rather than as noise.
    case bayer
    /// Error diffusion tuned to preserve edges.
    case sierraLite
    /// No conversion; the source is already one bit.
    case none

    public var displayName: String {
        switch self {
        case .threshold: "Threshold"
        case .floydSteinberg: "Floyd–Steinberg"
        case .atkinson: "Atkinson"
        case .bayer: "Ordered"
        case .sierraLite: "Sierra Lite"
        case .none: "None"
        }
    }
}

/// A bitmap the user supplied.
public struct ImageContent: Codable, Hashable, Sendable {
    /// Key into the document's asset store.
    public var assetIdentifier: String
    public var ditherMode: DitherMode
    /// Threshold in `0...1`, used by ``DitherMode/threshold`` and as a bias elsewhere.
    public var threshold: Double
    /// Brightness adjustment in `-1...1`.
    public var brightness: Double
    /// Contrast multiplier; `1` leaves the image alone.
    public var contrast: Double
    public var isInverted: Bool
    public var preservesAspectRatio: Bool
    /// Drop near-white pixels so a logo on white does not print a grey block.
    public var removesBackground: Bool

    public init(
        assetIdentifier: String,
        ditherMode: DitherMode = .floydSteinberg,
        threshold: Double = 0.5,
        brightness: Double = 0,
        contrast: Double = 1,
        isInverted: Bool = false,
        preservesAspectRatio: Bool = true,
        removesBackground: Bool = false
    ) {
        self.assetIdentifier = assetIdentifier
        self.ditherMode = ditherMode
        self.threshold = threshold
        self.brightness = brightness
        self.contrast = contrast
        self.isInverted = isInverted
        self.preservesAspectRatio = preservesAspectRatio
        self.removesBackground = removesBackground
    }
}

/// Geometric primitives.
public enum ShapeKind: String, Codable, Hashable, Sendable, CaseIterable {
    case rectangle
    case roundedRectangle
    case ellipse
    case triangle
    case diamond
    case star
    case hexagon
    case arrow
    case speechBubble
    case heart
    case cloud
    case shield
    case banner
}

/// A drawn shape.
public struct ShapeContent: Codable, Hashable, Sendable {
    public var kind: ShapeKind
    public var fill: FillStyle
    public var stroke: StrokeStyle
    /// Points on a star, or sides where the shape takes a count.
    public var pointCount: Int

    public init(
        kind: ShapeKind = .rectangle,
        fill: FillStyle = .none,
        stroke: StrokeStyle = .regular,
        pointCount: Int = 5
    ) {
        self.kind = kind
        self.fill = fill
        self.stroke = stroke
        self.pointCount = pointCount
    }
}

/// A straight rule.
public struct LineContent: Codable, Hashable, Sendable {
    public var stroke: StrokeStyle
    /// Angle in degrees; `0` is left to right.
    public var angle: Double
    /// Repeat the rule down the frame, as for a writing guide.
    public var repeatCount: Int
    /// Gap between repeats, in millimetres.
    public var repeatSpacing: Double

    public init(
        stroke: StrokeStyle = .regular,
        angle: Double = 0,
        repeatCount: Int = 1,
        repeatSpacing: Double = 4
    ) {
        self.stroke = stroke
        self.angle = angle
        self.repeatCount = max(1, repeatCount)
        self.repeatSpacing = repeatSpacing
    }
}

/// A ruled grid, for checklists and score sheets.
public struct TableContent: Codable, Hashable, Sendable {
    public var columns: Int
    public var rows: Int
    public var stroke: StrokeStyle
    /// Cell text in row-major order. Short arrays leave the rest blank.
    public var cells: [String]
    public var fontSize: Double
    public var hasHeaderRow: Bool

    public init(
        columns: Int = 2,
        rows: Int = 3,
        stroke: StrokeStyle = .hairline,
        cells: [String] = [],
        fontSize: Double = 7,
        hasHeaderRow: Bool = false
    ) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
        self.stroke = stroke
        self.cells = cells
        self.fontSize = fontSize
        self.hasHeaderRow = hasHeaderRow
    }

    public func cell(row: Int, column: Int) -> String {
        let index = row * columns + column
        return index < cells.count ? cells[index] : ""
    }
}

/// What an element draws.
public enum ElementContent: Codable, Hashable, Sendable {
    case text(TextContent)
    case barcode(BarcodeContent)
    case qrCode(QRContent)
    case symbol(SymbolContent)
    case image(ImageContent)
    case shape(ShapeContent)
    case border(BorderContent)
    case line(LineContent)
    case table(TableContent)

    /// A short, stable name for the kind, used in the layers list and in tests.
    public var kindIdentifier: String {
        switch self {
        case .text: "text"
        case .border: "border"
        case .barcode: "barcode"
        case .qrCode: "qrCode"
        case .symbol: "symbol"
        case .image: "image"
        case .shape: "shape"
        case .line: "line"
        case .table: "table"
        }
    }
}

/// One item on a label.
public struct LabelElement: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    /// Position and size in millimetres, before ``rotation``.
    public var frame: LabelRect
    /// Rotation about the frame's centre, in degrees clockwise.
    public var rotation: Double
    public var content: ElementContent
    /// Prevent selection and dragging in the editor.
    public var isLocked: Bool
    /// Skip when rendering, without deleting.
    public var isHidden: Bool
    /// User-supplied name for the layers list.
    public var name: String?

    public init(
        id: UUID = UUID(),
        frame: LabelRect,
        rotation: Double = 0,
        content: ElementContent,
        isLocked: Bool = false,
        isHidden: Bool = false,
        name: String? = nil
    ) {
        self.id = id
        self.frame = frame
        self.rotation = rotation
        self.content = content
        self.isLocked = isLocked
        self.isHidden = isHidden
        self.name = name
    }

    /// The fields this element needs supplied, excluding built-ins.
    public var placeholders: Set<String> {
        markers(includingBuiltIns: false)
    }

    /// Every marker this element refers to, built-ins included.
    public var allMarkers: Set<String> {
        markers(includingBuiltIns: true)
    }

    private func markers(includingBuiltIns: Bool) -> Set<String> {
        func scan(_ template: String) -> Set<String> {
            includingBuiltIns
                ? PlaceholderResolver.allPlaceholders(in: template)
                : PlaceholderResolver.placeholders(in: template)
        }

        switch content {
        case let .text(text): return scan(text.string)
        case let .barcode(barcode): return scan(barcode.value)
        case let .qrCode(qr): return scan(qr.value)
        case let .table(table):
            return table.cells.reduce(into: Set<String>()) { $0.formUnion(scan($1)) }
        default: return []
        }
    }

    /// A copy with every placeholder replaced from `row`.
    public func resolving(_ row: [String: String]) -> LabelElement {
        var copy = self
        switch content {
        case var .text(text):
            text.string = PlaceholderResolver.resolve(text.string, with: row)
            copy.content = .text(text)
        case var .barcode(barcode):
            barcode.value = PlaceholderResolver.resolve(barcode.value, with: row)
            copy.content = .barcode(barcode)
        case var .qrCode(qr):
            qr.value = PlaceholderResolver.resolve(qr.value, with: row)
            copy.content = .qrCode(qr)
        case var .table(table):
            table.cells = table.cells.map { PlaceholderResolver.resolve($0, with: row) }
            copy.content = .table(table)
        default:
            break
        }
        return copy
    }
}
