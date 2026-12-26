import Foundation
import LabelKit
import NiimbotKit

/// Where a template appears in the browser.
public enum TemplateCategory: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case nameTags
    case classroomLabels
    case storage
    case booksAndLibrary
    case organisation
    case rewards
    case safety
    case events
    case food
    case office
    case home
    case tech

    public var id: String { rawValue }

    /// Stable key the UI turns into a translated title.
    public var identifier: String { rawValue }

    /// SF Symbol shown beside the category.
    public var symbolName: String {
        switch self {
        case .nameTags: "person.text.rectangle"
        case .classroomLabels: "graduationcap"
        case .storage: "shippingbox"
        case .booksAndLibrary: "books.vertical"
        case .organisation: "checklist"
        case .rewards: "star.circle"
        case .safety: "exclamationmark.triangle"
        case .events: "calendar"
        case .food: "fork.knife"
        case .office: "printer"
        case .home: "house"
        case .tech: "laptopcomputer"
        }
    }

    /// English name, used as the fallback when a translation is missing.
    public var englishName: String {
        switch self {
        case .nameTags: "Name Tags"
        case .classroomLabels: "Classroom"
        case .storage: "Storage & Bins"
        case .booksAndLibrary: "Books & Library"
        case .organisation: "Organisation"
        case .rewards: "Rewards & Behaviour"
        case .safety: "Safety"
        case .events: "Events"
        case .food: "Food & Allergies"
        case .office: "Office & Admin"
        case .home: "Home"
        case .tech: "Devices & Tech"
        }
    }
}

/// One thing the user fills in before a template becomes a label.
public struct TemplateField: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case text
        case multilineText
        case number
        case date
        /// A fixed set of options, offered as a picker.
        case choice([String])
    }

    /// The placeholder key this field fills, e.g. `name`.
    public var id: String
    /// English label; translated in the UI by key.
    public var label: String
    /// Example text shown in the empty field.
    public var placeholder: String
    public var defaultValue: String
    public var kind: Kind
    /// Whether a label can be produced with this left blank.
    public var isRequired: Bool

    public init(
        id: String,
        label: String,
        placeholder: String = "",
        defaultValue: String = "",
        kind: Kind = .text,
        isRequired: Bool = true
    ) {
        self.id = id
        self.label = label
        self.placeholder = placeholder
        self.defaultValue = defaultValue
        self.kind = kind
        self.isRequired = isRequired
    }
}

/// Everything a template needs to build a document.
public struct TemplateContext: Sendable {
    /// The physical label being designed for.
    public var size: LabelSize
    /// The user's answers, keyed by field identifier.
    public var values: [String: String]
    /// Stock loaded in the printer.
    public var labelType: LabelType
    /// Font the design should prefer, or `nil` for the template's own choice.
    public var fontIdentifier: String?

    public init(
        size: LabelSize,
        values: [String: String] = [:],
        labelType: LabelType = .withGaps,
        fontIdentifier: String? = nil
    ) {
        self.size = size
        self.values = values
        self.labelType = labelType
        self.fontIdentifier = fontIdentifier
    }

    /// The value for a field, falling back to its placeholder so a preview is
    /// never blank.
    public func value(_ key: String, default fallback: String = "") -> String {
        if let value = values[key], !value.isEmpty { return value }
        return fallback
    }

    /// A `{{key}}` marker, so a template can be driven by merged data instead of
    /// fixed text. This is what makes any name-tag template a class-set
    /// template without a second design.
    public func marker(_ key: String) -> String { "{{\(key)}}" }

    /// The value if one was given, otherwise a merge marker.
    public func valueOrMarker(_ key: String) -> String {
        if let value = values[key], !value.isEmpty { return value }
        return marker(key)
    }
}

/// A ready-made design that adapts to the label it is placed on.
///
/// Templates are parametric rather than fixed. A teacher with 50×30 mm stock
/// and a teacher with 40×12 mm tape should both get a name tag that looks
/// deliberate, and neither should have to redraw it. Every template therefore
/// takes the label size and lays itself out against that, rather than carrying
/// hard-coded coordinates.
public struct LabelTemplate: Identifiable, Sendable {
    public typealias Builder = @Sendable (TemplateContext) -> LabelDocument

    public var id: String
    public var name: String
    /// One line explaining what it is for.
    public var summary: String
    public var category: TemplateCategory
    public var tags: [String]
    public var fields: [TemplateField]
    /// The size the preview uses and the size the design was drawn against.
    public var preferredSize: LabelSize
    /// Smallest label this design stays legible on.
    public var minimumSize: LabelSize
    /// Whether merged data can drive it, producing one label per row.
    public var supportsBatch: Bool

    private let builder: Builder

    public init(
        id: String,
        name: String,
        summary: String,
        category: TemplateCategory,
        tags: [String] = [],
        fields: [TemplateField] = [],
        preferredSize: LabelSize = LabelSize(width: 50, height: 30),
        minimumSize: LabelSize = LabelSize(width: 25, height: 12),
        supportsBatch: Bool = true,
        builder: @escaping Builder
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.category = category
        self.tags = tags
        self.fields = fields
        self.preferredSize = preferredSize
        self.minimumSize = minimumSize
        self.supportsBatch = supportsBatch
        self.builder = builder
    }

    /// Build a document for a given label and set of answers.
    public func makeDocument(_ context: TemplateContext) -> LabelDocument {
        var document = builder(context)
        document.templateIdentifier = id
        if document.name.isEmpty { document.name = name }
        document.labelType = context.labelType
        if let font = context.fontIdentifier { document.defaultFontIdentifier = font }
        return document
    }

    /// Build a document at the template's own preferred size, with example text.
    ///
    /// Used for the browser's previews, which must look like finished labels
    /// rather than like empty frames. Built-in markers are resolved too, so a
    /// preview shows a date rather than the characters `{{date}}`.
    ///
    /// - Parameter date: fixed by the tests so that preview rendering is
    ///   deterministic; the app passes nothing and gets today.
    public func makePreview(date: Date? = nil, locale: Locale = .current) -> LabelDocument {
        var values: [String: String] = [:]
        for field in fields {
            values[field.id] = field.defaultValue.isEmpty ? field.placeholder : field.defaultValue
        }

        var document = makeDocument(TemplateContext(size: preferredSize, values: values))

        // A field whose own default is a marker — the date stamp's `{{date}}` —
        // must not be fed back in as data, or it would shadow the built-in it
        // was asking for and print the marker literally.
        let literalValues = values.filter { !PlaceholderResolver.containsPlaceholders($0.value) }
        document.elements = document.elements.map { element in
            var resolved = element
            switch element.content {
            case var .text(text):
                text.string = PlaceholderResolver.resolve(
                    text.string, with: literalValues, rowNumber: 1, date: date, locale: locale
                )
                resolved.content = .text(text)
            case var .barcode(barcode):
                barcode.value = PlaceholderResolver.resolve(
                    barcode.value, with: literalValues, rowNumber: 1, date: date, locale: locale
                )
                resolved.content = .barcode(barcode)
            case var .qrCode(code):
                code.value = PlaceholderResolver.resolve(
                    code.value, with: literalValues, rowNumber: 1, date: date, locale: locale
                )
                resolved.content = .qrCode(code)
            default:
                break
            }
            return resolved
        }
        return document
    }

    /// Whether this design stays legible on a given label.
    public func fits(_ size: LabelSize) -> Bool {
        size.width >= minimumSize.width && size.height >= minimumSize.height
    }
}

extension LabelTemplate: Hashable {
    public static func == (lhs: LabelTemplate, rhs: LabelTemplate) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The catalogue of ready-made designs.
public struct TemplateLibrary: Sendable {
    public let templates: [LabelTemplate]
    private let byID: [String: LabelTemplate]

    public init(templates: [LabelTemplate]) {
        // Ordered by category, then by name. Sorting by identifier put the date
        // stamp first and the name tags halfway down, which is not how anyone
        // looks for a label.
        let categoryRank = Dictionary(
            uniqueKeysWithValues: TemplateCategory.allCases.enumerated().map { ($0.element, $0.offset) }
        )
        self.templates = templates.sorted { lhs, rhs in
            let left = categoryRank[lhs.category] ?? .max
            let right = categoryRank[rhs.category] ?? .max
            return left != right ? left < right : lhs.name < rhs.name
        }
        byID = Dictionary(templates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Everything BetterNiim ships.
    public static let shared = TemplateLibrary(templates: TemplateCatalogue.all)

    public var count: Int { templates.count }

    public func template(id: String) -> LabelTemplate? { byID[id] }

    public func templates(in category: TemplateCategory) -> [LabelTemplate] {
        templates.filter { $0.category == category }
    }

    /// Categories that actually have designs in them.
    public var populatedCategories: [TemplateCategory] {
        let present = Set(templates.map(\.category))
        return TemplateCategory.allCases.filter { present.contains($0) }
    }

    /// Designs that suit a given label, best fit first.
    ///
    /// "Best" is closeness of aspect ratio: a design drawn for a wide tape looks
    /// wrong squeezed onto a square label even when it technically fits.
    public func templates(fitting size: LabelSize, in category: TemplateCategory? = nil) -> [LabelTemplate] {
        let candidates = category.map(templates(in:)) ?? templates
        return candidates
            .filter { $0.fits(size) }
            .sorted { lhs, rhs in
                let target = size.aspectRatio
                let left = abs(lhs.preferredSize.aspectRatio - target)
                let right = abs(rhs.preferredSize.aspectRatio - target)
                return left != right ? left < right : lhs.id < rhs.id
            }
    }

    /// Search names, summaries and tags.
    public func search(_ query: String) -> [LabelTemplate] {
        let words = query
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return templates }

        return templates.filter { template in
            let haystack = ([template.name, template.summary, template.category.englishName]
                + template.tags)
                .joined(separator: " ")
                .lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
    }
}
