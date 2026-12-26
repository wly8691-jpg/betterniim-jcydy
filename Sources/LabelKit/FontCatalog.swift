import CoreGraphics
import CoreText
import Foundation

/// A typeface offered to the user.
public struct LabelFont: Hashable, Sendable, Identifiable {
    /// Stable key stored in documents, e.g. `atkinson-hyperlegible`.
    public var id: String
    /// PostScript name used to instantiate the font.
    public var postScriptName: String
    /// Name shown in the picker.
    public var displayName: String
    /// Grouping in the picker.
    public var category: Category
    /// Why a teacher might pick this one, shown as a subtitle.
    public var note: String?
    /// Whether the file ships with the app rather than coming from the system.
    public var isBundled: Bool

    public enum Category: String, Hashable, Sendable, CaseIterable {
        case classroom
        case accessible
        case sansSerif
        case serif
        case display
        case monospace
        case handwriting

        public var identifier: String { rawValue }
    }

    public init(
        id: String,
        postScriptName: String,
        displayName: String,
        category: Category,
        note: String? = nil,
        isBundled: Bool = false
    ) {
        self.id = id
        self.postScriptName = postScriptName
        self.displayName = displayName
        self.category = category
        self.note = note
        self.isBundled = isBundled
    }
}

/// Resolves a document's font identifier to something Core Text can draw with.
public protocol FontProviding: Sendable {
    func font(
        identifier: String?,
        size: CGFloat,
        bold: Bool,
        italic: Bool
    ) -> CTFont

    var availableFonts: [LabelFont] { get }
}

/// The fonts BetterNiim offers, and the machinery to load the bundled ones.
///
/// Choice here is not decoration. A name tag for a five-year-old wants a font
/// whose `a` and `g` match what they are taught to write; a label a dyslexic
/// student has to read wants weighted letterforms that resist flipping. Those
/// are different fonts, and neither is the system default.
public struct FontCatalog: FontProviding {
    public static let shared = FontCatalog()

    /// Identifier of the font used when a document names none.
    public static let defaultFontIdentifier = "system-sans"

    private static let registrationToken = FontRegistration()

    public init() {
        // Registering is idempotent and cheap after the first call.
        Self.registrationToken.registerBundledFonts()
    }

    public var availableFonts: [LabelFont] {
        Self.catalogue.filter { candidate in
            candidate.postScriptName.isEmpty
                || CTFontManagerCopyAvailablePostScriptNames() as? [String] == nil
                || isAvailable(candidate.postScriptName)
        }
    }

    /// Fonts that are definitely usable on this device.
    public var resolvableFonts: [LabelFont] {
        Self.catalogue.filter { $0.postScriptName.isEmpty || isAvailable($0.postScriptName) }
    }

    private func isAvailable(_ postScriptName: String) -> Bool {
        let font = CTFontCreateWithName(postScriptName as CFString, 12, nil)
        let actual = CTFontCopyPostScriptName(font) as String
        return actual.caseInsensitiveCompare(postScriptName) == .orderedSame
    }

    public func font(
        identifier: String?,
        size: CGFloat,
        bold: Bool,
        italic: Bool
    ) -> CTFont {
        let entry = Self.catalogue.first { $0.id == identifier }

        // An empty PostScript name means "whatever the system calls its UI font",
        // which differs per platform and cannot be named statically.
        if let entry, !entry.postScriptName.isEmpty {
            let base = CTFontCreateWithName(entry.postScriptName as CFString, size, nil)
            if CTFontCopyPostScriptName(base) as String == entry.postScriptName {
                return applyTraits(to: base, size: size, bold: bold, italic: italic)
            }
        }

        var traits: CTFontSymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }

        let system = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        guard !traits.isEmpty else { return system }
        return CTFontCreateCopyWithSymbolicTraits(system, size, nil, traits, traits) ?? system
    }

    private func applyTraits(
        to font: CTFont,
        size: CGFloat,
        bold: Bool,
        italic: Bool
    ) -> CTFont {
        var traits: CTFontSymbolicTraits = []
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        guard !traits.isEmpty else { return font }
        // A bundled family may have no italic cut; falling back to the upright
        // face beats substituting an unrelated system font mid-label.
        return CTFontCreateCopyWithSymbolicTraits(font, size, nil, traits, traits) ?? font
    }

    /// Every font BetterNiim knows about.
    ///
    /// Bundled entries are open-licensed faces shipped with the app so that a
    /// design opens identically on a Mac, an iPad and someone else's device.
    public static let catalogue: [LabelFont] = [
        LabelFont(
            id: defaultFontIdentifier,
            postScriptName: "",
            displayName: "System",
            category: .sansSerif,
            note: "Matches the rest of the device"
        ),
        LabelFont(
            id: "atkinson-hyperlegible",
            postScriptName: "AtkinsonHyperlegible-Regular",
            displayName: "Atkinson Hyperlegible",
            category: .accessible,
            note: "Drawn for low vision; letters stay distinct at small sizes",
            isBundled: true
        ),
        LabelFont(
            id: "andika",
            postScriptName: "Andika",
            displayName: "Andika",
            category: .classroom,
            note: "Single-storey a and g, as taught in early literacy",
            isBundled: true
        ),
        LabelFont(
            id: "lexend",
            postScriptName: "Lexend-Regular",
            displayName: "Lexend",
            category: .accessible,
            note: "Wide spacing shown to help reading fluency",
            isBundled: true
        ),
        LabelFont(
            id: "opendyslexic",
            postScriptName: "OpenDyslexic-Regular",
            displayName: "OpenDyslexic",
            category: .accessible,
            note: "Weighted bottoms make letters harder to flip",
            isBundled: true
        ),
        LabelFont(
            id: "inter",
            postScriptName: "Inter-Regular",
            displayName: "Inter",
            category: .sansSerif,
            note: "Even, neutral, reads well very small",
            isBundled: true
        ),
        LabelFont(
            id: "archivo",
            postScriptName: "Archivo-SemiBold",
            displayName: "Archivo SemiBold",
            category: .sansSerif,
            note: "Grotesque drawn for signage; the weight that holds up small",
            isBundled: true
        ),
        LabelFont(
            id: "archivo-black",
            postScriptName: "ArchivoBlack-Regular",
            displayName: "Archivo Black",
            category: .display,
            note: "Very heavy; good for a single word across a bin label",
            isBundled: true
        ),
        LabelFont(
            id: "eb-garamond",
            postScriptName: "EBGaramond-Regular",
            displayName: "EB Garamond",
            category: .serif,
            note: "Book serif, for library and reading-corner labels",
            isBundled: true
        ),
        LabelFont(
            id: "patrick-hand",
            postScriptName: "PatrickHand-Regular",
            displayName: "Patrick Hand",
            category: .handwriting,
            note: "Tidy print handwriting",
            isBundled: true
        ),
        LabelFont(
            id: "caveat",
            postScriptName: "Caveat-Regular",
            displayName: "Caveat",
            category: .handwriting,
            note: "Casual handwriting, good for name tags",
            isBundled: true
        ),
        LabelFont(
            id: "jetbrains-mono",
            postScriptName: "JetBrainsMono-Regular",
            displayName: "JetBrains Mono",
            category: .monospace,
            note: "Fixed width; unmistakable 0 and O for asset tags",
            isBundled: true
        ),
        LabelFont(
            id: "bebas-neue",
            postScriptName: "BebasNeue-Regular",
            displayName: "Bebas Neue",
            category: .display,
            note: "Tall condensed caps; fits long words on narrow tape",
            isBundled: true
        ),
    ]

    /// The catalogue entry for an identifier, if there is one.
    public static func entry(for identifier: String?) -> LabelFont? {
        guard let identifier else { return nil }
        return catalogue.first { $0.id == identifier }
    }

    /// Register the bundled files without needing an instance.
    ///
    /// SwiftUI asks for faces by PostScript name through `Font.custom`, which
    /// knows nothing about this type, so a specimen list has to make sure the
    /// files are registered before it draws.
    public static func ensureRegistered() {
        registrationToken.registerBundledFonts()
    }

    /// The catalogue grouped for a picker.
    public static func byCategory() -> [(LabelFont.Category, [LabelFont])] {
        LabelFont.Category.allCases.compactMap { category in
            let fonts = catalogue.filter { $0.category == category }
            return fonts.isEmpty ? nil : (category, fonts)
        }
    }
}

/// Registers the bundled font files with Core Text, exactly once.
private final class FontRegistration: @unchecked Sendable {
    private var hasRegistered = false
    private let lock = NSLock()

    func registerBundledFonts() {
        lock.lock()
        defer { lock.unlock() }
        guard !hasRegistered else { return }
        hasRegistered = true

        // SwiftPM's `.process` rule flattens the resource directory, so the files
        // land at the bundle root; an Xcode target that copies the folder keeps
        // the `Fonts` subdirectory. Look in both rather than depend on which
        // build system produced the bundle — getting this wrong is silent, and
        // shows up only as every label quietly drawing in the system face.
        let urls = ["otf", "ttf"].flatMap { ext in
            (Bundle.module.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [])
                + (Bundle.module.urls(forResourcesWithExtension: ext, subdirectory: "Fonts") ?? [])
        }
        guard !urls.isEmpty else { return }

        // Failures are deliberately ignored: a font that will not register makes
        // the picker fall back to the system face, which is a cosmetic loss, not
        // a reason to refuse to draw a label.
        CTFontManagerRegisterFontURLs(urls as CFArray, .process, true, nil)
    }
}
