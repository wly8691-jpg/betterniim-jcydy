import Foundation
import NiimbotKit

/// Blank space kept clear at the edges of a label, in millimetres.
public struct LabelInsets: Codable, Hashable, Sendable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double

    public init(top: Double = 0, leading: Double = 0, bottom: Double = 0, trailing: Double = 0) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public init(all: Double) {
        self.init(top: all, leading: all, bottom: all, trailing: all)
    }

    public static let zero = LabelInsets()
    /// A one-millimetre margin, which covers the mechanical tolerance of a
    /// die-cut label without visibly shrinking the design.
    public static let standard = LabelInsets(all: 1)
}

/// A label design.
///
/// This is the document that gets saved, synced, exported and printed. It is a
/// plain value: no graphics objects, no printer state, nothing that cannot be
/// written to JSON and read back on another platform.
public struct LabelDocument: Identifiable, Codable, Hashable, Sendable {
    /// The newest format this build can read.
    public static let currentFormatVersion = 2

    /// The oldest format that can represent this particular document.
    ///
    /// Written at save time rather than fixed, so a document is only marked as
    /// needing a newer app when it actually uses something a newer app added.
    /// Stamping every save with the current version would make an older build
    /// refuse a plain text label it understands perfectly well.
    ///
    /// - 1: the original.
    /// - 2: borders.
    public var requiredFormatVersion: Int {
        elements.contains { if case .border = $0.content { true } else { false } } ? 2 : 1
    }

    public var formatVersion: Int
    public var id: UUID
    public var name: String
    /// Physical label size in millimetres, before ``orientation``.
    public var size: LabelSize
    public var orientation: LabelOrientation
    public var elements: [LabelElement]
    public var margins: LabelInsets
    /// Print the whole label as white on black.
    public var isInverted: Bool
    /// Font used by text elements that name none.
    public var defaultFontIdentifier: String?
    /// The stock this design expects.
    public var labelType: LabelType
    /// Rows to merge, for a batch run.
    public var dataSet: LabelDataSet?
    /// Embedded images, keyed by ``ImageContent/assetIdentifier``.
    public var assets: [String: Data]
    public var createdAt: Date
    public var modifiedAt: Date
    /// Identifier of the stencil this began as, kept for provenance.
    public var templateIdentifier: String?
    public var tags: [String]
    /// Copies of each page to print.
    public var copies: Int

    public init(
        formatVersion: Int = LabelDocument.currentFormatVersion,
        id: UUID = UUID(),
        name: String = "",
        size: LabelSize = LabelSize(width: 50, height: 30),
        orientation: LabelOrientation = .portrait,
        elements: [LabelElement] = [],
        margins: LabelInsets = .standard,
        isInverted: Bool = false,
        defaultFontIdentifier: String? = nil,
        labelType: LabelType = .withGaps,
        dataSet: LabelDataSet? = nil,
        assets: [String: Data] = [:],
        createdAt: Date = Date(),
        modifiedAt: Date = Date(),
        templateIdentifier: String? = nil,
        tags: [String] = [],
        copies: Int = 1
    ) {
        self.formatVersion = formatVersion
        self.id = id
        self.name = name
        self.size = size
        self.orientation = orientation
        self.elements = elements
        self.margins = margins
        self.isInverted = isInverted
        self.defaultFontIdentifier = defaultFontIdentifier
        self.labelType = labelType
        self.dataSet = dataSet
        self.assets = assets
        // Normalised on the way in so that a document is byte-identical to
        // itself after a save and a load. `Date` carries far more precision than
        // any timestamp format keeps, and without this every round trip looks
        // like an edit to sync.
        self.createdAt = createdAt.roundedToMilliseconds
        self.modifiedAt = modifiedAt.roundedToMilliseconds
        self.templateIdentifier = templateIdentifier
        self.tags = tags
        self.copies = max(1, copies)
    }

    /// The size actually drawn, after orientation.
    public var renderedSize: LabelSize {
        orientation.swapsAxes ? size.transposed : size
    }

    /// The full label area.
    public var bounds: LabelRect {
        LabelRect(origin: .zero, size: renderedSize)
    }

    /// The area inside the margins.
    public var contentBounds: LabelRect {
        bounds.inset(
            top: margins.top,
            left: margins.leading,
            bottom: margins.bottom,
            right: margins.trailing
        )
    }

    /// Every field name the design refers to.
    public var placeholders: Set<String> {
        elements.reduce(into: Set<String>()) { $0.formUnion($1.placeholders) }
    }

    /// Every marker the design refers to, built-ins included.
    public var allMarkers: Set<String> {
        elements.reduce(into: Set<String>()) { $0.formUnion($1.allMarkers) }
    }

    /// Whether this design is driven by merged data.
    ///
    /// Built-in markers count. A sheet of thirty labels numbered only by
    /// `{{#}}` varies per row just as much as one that names a field, and
    /// treating it as a single label would silently print one.
    public var isBatch: Bool {
        guard let dataSet, !dataSet.isEmpty else { return false }
        return !allMarkers.isEmpty
    }

    /// How many distinct labels a print run would produce.
    public var pageCount: Int {
        isBatch ? (dataSet?.count ?? 1) : 1
    }

    /// Elements that will actually be drawn.
    public var visibleElements: [LabelElement] {
        elements.filter { !$0.isHidden }
    }

    /// Elements that stray outside the label.
    ///
    /// Surfaced in the editor as a warning rather than silently clipped, because
    /// a name tag with the last letter missing is worse than one that never
    /// printed.
    public func overflowingElements() -> [LabelElement] {
        let area = bounds
        return visibleElements.filter { !$0.frame.isContained(in: area) }
    }

    /// One document per data row, with placeholders resolved.
    ///
    /// A design with no data still goes through resolution, against an empty
    /// row. That is what makes `{{date}}` print today's date and
    /// `{{name|Guest}}` print "Guest" on a design nobody merged anything into —
    /// without it, a date stamp prints the characters `{{date}}`.
    public func resolvedPages(date: Date? = nil, locale: Locale = .current) -> [LabelDocument] {
        let rows: [[String: String]] = isBatch ? (dataSet?.rows ?? [[:]]) : [[:]]

        return rows.enumerated().map { index, row in
            var page = self
            page.elements = elements.map { element in
                var resolved = element
                switch element.content {
                case var .text(text):
                    text.string = PlaceholderResolver.resolve(
                        text.string, with: row, rowNumber: index + 1, date: date, locale: locale
                    )
                    resolved.content = .text(text)
                case var .barcode(barcode):
                    barcode.value = PlaceholderResolver.resolve(
                        barcode.value, with: row, rowNumber: index + 1, date: date, locale: locale
                    )
                    resolved.content = .barcode(barcode)
                case var .qrCode(qr):
                    qr.value = PlaceholderResolver.resolve(
                        qr.value, with: row, rowNumber: index + 1, date: date, locale: locale
                    )
                    resolved.content = .qrCode(qr)
                case var .table(table):
                    table.cells = table.cells.map {
                        PlaceholderResolver.resolve(
                            $0, with: row, rowNumber: index + 1, date: date, locale: locale
                        )
                    }
                    resolved.content = .table(table)
                default:
                    break
                }
                return resolved
            }
            page.dataSet = nil
            return page
        }
    }

    /// Markers that would still be printed literally, after merging.
    ///
    /// A label that reaches the printer reading `{{name}}` has wasted a label
    /// and a teacher's time. This is what the print flow checks before sending
    /// anything: a design with a field nobody filled in and no list to merge is
    /// not ready to print, and saying so costs nothing.
    public func unresolvedMarkers(date: Date? = nil, locale: Locale = .current) -> Set<String> {
        var found = Set<String>()
        for page in resolvedPages(date: date, locale: locale) {
            for element in page.visibleElements {
                found.formUnion(element.allMarkers)
            }
        }
        return found
    }

    /// Whether every field on the design has something to print.
    public var isReadyToPrint: Bool {
        unresolvedMarkers().isEmpty
    }

    // MARK: - Editing

    /// Stamp the document as changed, at the precision the format stores.
    public mutating func touch(_ date: Date = Date()) {
        modifiedAt = date.roundedToMilliseconds
    }

    public mutating func add(_ element: LabelElement) {
        elements.append(element)
        touch()
    }

    public mutating func remove(id: UUID) {
        elements.removeAll { $0.id == id }
        touch()
    }

    public mutating func update(_ element: LabelElement) {
        guard let index = elements.firstIndex(where: { $0.id == element.id }) else { return }
        elements[index] = element
        touch()
    }

    public func element(id: UUID) -> LabelElement? {
        elements.first { $0.id == id }
    }

    /// Move an element to the front of the drawing order.
    public mutating func bringToFront(id: UUID) {
        guard let index = elements.firstIndex(where: { $0.id == id }) else { return }
        let element = elements.remove(at: index)
        elements.append(element)
        touch()
    }

    public mutating func sendToBack(id: UUID) {
        guard let index = elements.firstIndex(where: { $0.id == id }) else { return }
        let element = elements.remove(at: index)
        elements.insert(element, at: 0)
        touch()
    }

    /// A copy with fresh identifiers, for "duplicate".
    public func duplicated(named newName: String? = nil) -> LabelDocument {
        var copy = self
        copy.id = UUID()
        copy.name = newName ?? name
        copy.elements = elements.map { element in
            var fresh = element
            fresh.id = UUID()
            return fresh
        }
        copy.createdAt = Date().roundedToMilliseconds
        copy.modifiedAt = copy.createdAt
        return copy
    }

    // MARK: - Interchange

    /// JSON encoder configured for the on-disk format.
    ///
    /// Sorted keys and ISO-8601 dates make two saves of an unchanged document
    /// byte-identical, which is what lets sync avoid pointless conflicts and
    /// lets the tests compare fixtures directly.
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        // Fractional seconds are kept: plain ISO-8601 truncates to the second,
        // so a document saved and reloaded would differ from itself and sync
        // would see a spurious edit on every round trip.
        encoder.dateEncodingStrategy = .formatted(iso8601Formatter)
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .formatted(iso8601Formatter)
        return decoder
    }

    /// ISO-8601 with fractional seconds, in UTC, independent of the user's locale.
    static let iso8601Formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZZZZZ"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    public func encoded() throws -> Data {
        var copy = self
        copy.formatVersion = requiredFormatVersion
        return try Self.makeEncoder().encode(copy)
    }

    public static func decoded(from data: Data) throws -> LabelDocument {
        let document = try makeDecoder().decode(LabelDocument.self, from: data)
        guard document.formatVersion <= currentFormatVersion else {
            throw DocumentError.formatTooNew(
                found: document.formatVersion,
                supported: currentFormatVersion
            )
        }
        return document
    }

    /// Equality is about the design, not about the file it came from.
    ///
    /// ``formatVersion`` is a property of a *saving*: it records which build
    /// could read the bytes, and `encoded()` sets it from the content. Two
    /// documents holding the same elements are the same design whatever stamp a
    /// particular save happened to write, and a round-trip test that says
    /// otherwise is testing the stamp.
    public static func == (lhs: LabelDocument, rhs: LabelDocument) -> Bool {
        lhs.id == rhs.id
            && lhs.name == rhs.name
            && lhs.size == rhs.size
            && lhs.orientation == rhs.orientation
            && lhs.elements == rhs.elements
            && lhs.margins == rhs.margins
            && lhs.isInverted == rhs.isInverted
            && lhs.defaultFontIdentifier == rhs.defaultFontIdentifier
            && lhs.labelType == rhs.labelType
            && lhs.dataSet == rhs.dataSet
            && lhs.assets == rhs.assets
            && lhs.createdAt == rhs.createdAt
            && lhs.modifiedAt == rhs.modifiedAt
            && lhs.templateIdentifier == rhs.templateIdentifier
            && lhs.tags == rhs.tags
            && lhs.copies == rhs.copies
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(name)
        hasher.combine(size)
        hasher.combine(elements)
    }

    public enum DocumentError: Error, Hashable, Sendable {
        case formatTooNew(found: Int, supported: Int)
    }
}

extension LabelDocument.DocumentError: CustomStringConvertible {
    public var description: String {
        switch self {
        case let .formatTooNew(found, supported):
            "this label was made with a newer version of BetterNiim "
                + "(format \(found); this build understands \(supported))"
        }
    }
}


extension Date {
    /// This instant as the document format would store and reload it.
    ///
    /// `Date` is a floating-point number of seconds and no textual timestamp
    /// keeps all of it, so a saved document would otherwise differ from the one
    /// in memory and sync would see an edit that never happened.
    ///
    /// Normalising *through the encoder's own formatter* rather than by
    /// arithmetic is what makes this exact: rounding to the millisecond by hand
    /// and letting the formatter truncate disagree on values that land near a
    /// boundary, which showed up as a test that failed roughly one run in ten.
    var roundedToMilliseconds: Date {
        let formatter = LabelDocument.iso8601Formatter
        return formatter.date(from: formatter.string(from: self)) ?? self
    }
}
