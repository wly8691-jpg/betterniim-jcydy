import CoreGraphics
import Foundation
import LabelKit
import NiimbotKit
import Observation
import StencilKit
import SwiftUI

/// The clipart catalogue, as the renderer's symbol provider.
public enum StencilProvider {
    public static let shared: any SymbolProviding = ClipartCatalog.shared
}

/// A label size the user can pick from.
public struct LabelPreset: Identifiable, Hashable, Sendable {
    public var id: String { "\(size.width)x\(size.height)" }
    public var size: LabelSize
    public var name: String
    /// Whether this is one of the sizes NIIMBOT actually sells.
    public var isCommon: Bool

    public init(size: LabelSize, name: String, isCommon: Bool = true) {
        self.size = size
        self.name = name
        self.isCommon = isCommon
    }

    /// The stock sizes NIIMBOT sells, which is what a teacher will have bought.
    ///
    /// Ordered smallest first so the picker reads as a progression rather than
    /// as an arbitrary list.
    public static let common: [LabelPreset] = [
        LabelPreset(size: LabelSize(width: 12, height: 22), name: "12 × 22"),
        LabelPreset(size: LabelSize(width: 12, height: 40), name: "12 × 40"),
        LabelPreset(size: LabelSize(width: 14, height: 28), name: "14 × 28"),
        LabelPreset(size: LabelSize(width: 15, height: 30), name: "15 × 30"),
        LabelPreset(size: LabelSize(width: 15, height: 50), name: "15 × 50"),
        LabelPreset(size: LabelSize(width: 20, height: 30), name: "20 × 30"),
        LabelPreset(size: LabelSize(width: 25, height: 25), name: "25 × 25"),
        LabelPreset(size: LabelSize(width: 25, height: 78), name: "25 × 78"),
        LabelPreset(size: LabelSize(width: 30, height: 15), name: "30 × 15"),
        LabelPreset(size: LabelSize(width: 40, height: 12), name: "40 × 12"),
        LabelPreset(size: LabelSize(width: 40, height: 30), name: "40 × 30"),
        LabelPreset(size: LabelSize(width: 45, height: 30), name: "45 × 30"),
        LabelPreset(size: LabelSize(width: 50, height: 30), name: "50 × 30"),
        LabelPreset(size: LabelSize(width: 50, height: 80), name: "50 × 80"),
        LabelPreset(size: LabelSize(width: 60, height: 40), name: "60 × 40"),
        LabelPreset(size: LabelSize(width: 70, height: 40), name: "70 × 40"),
        LabelPreset(size: LabelSize(width: 75, height: 50), name: "75 × 50"),
    ]

    /// Presets a given printer can actually feed.
    ///
    /// Measured against what the printer can *feed*, not what it can print on.
    /// Filtering by the printable width leaves a B1 unable to offer the 50 x 30
    /// stock it is sold with, which is the size most of its users have.
    public static func presets(for model: PrinterModelInfo?) -> [LabelPreset] {
        guard let model else { return common }
        let widthLimit = model.feedableWidthMM + 0.5
        return common.filter { $0.size.width <= widthLimit }
    }
}

/// Settings the user has chosen, and the app-wide state that is not a printer.
@Observable
@MainActor
public final class AppModel {
    /// Whether designs sync through the user's own iCloud.
    ///
    /// Changing this rebuilds the store, so it is applied at the next launch
    /// rather than mid-session: silently migrating a library while the user is
    /// looking at it is a good way to lose one.
    public var cloudSyncEnabled: Bool {
        didSet { defaults.set(cloudSyncEnabled, forKey: Keys.cloudSync) }
    }

    /// The label size new designs start at.
    public var defaultLabelSize: LabelSize {
        didSet {
            defaults.set(defaultLabelSize.width, forKey: Keys.defaultWidth)
            defaults.set(defaultLabelSize.height, forKey: Keys.defaultHeight)
        }
    }

    /// Font new text starts in.
    public var defaultFontIdentifier: String {
        didSet { defaults.set(defaultFontIdentifier, forKey: Keys.defaultFont) }
    }

    /// Whether the canvas shows the millimetre rulers.
    public var showsRulers: Bool {
        didSet { defaults.set(showsRulers, forKey: Keys.showsRulers) }
    }

    /// Whether elements snap to the margins and to each other.
    public var snapsToGuides: Bool {
        didSet { defaults.set(snapsToGuides, forKey: Keys.snapping) }
    }

    /// True until the user has been past the welcome screen once.
    public var needsWelcome: Bool {
        didSet { defaults.set(!needsWelcome, forKey: Keys.hasSeenWelcome) }
    }

    public let templates = TemplateLibrary.shared
    public let clipart = ClipartCatalog.shared

    /// Where settings are read from *and written to*.
    ///
    /// Held rather than reaching for `.standard` in each setter: without this a
    /// test that injects its own store still writes to the real one, which is
    /// both a leak between tests and a lie about what the initialiser does.
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        cloudSyncEnabled = defaults.bool(forKey: Keys.cloudSync)
        let width = defaults.double(forKey: Keys.defaultWidth)
        let height = defaults.double(forKey: Keys.defaultHeight)
        defaultLabelSize = width > 0 && height > 0
            ? LabelSize(width: width, height: height)
            : LabelSize(width: 50, height: 30)
        defaultFontIdentifier = defaults.string(forKey: Keys.defaultFont)
            ?? FontCatalog.defaultFontIdentifier
        showsRulers = defaults.object(forKey: Keys.showsRulers) as? Bool ?? true
        snapsToGuides = defaults.object(forKey: Keys.snapping) as? Bool ?? true
        needsWelcome = UITestSupport.skipsWelcome
            ? false
            : !defaults.bool(forKey: Keys.hasSeenWelcome)
    }

    enum Keys {
        static let cloudSync = "betterniim.cloudSync"
        static let defaultWidth = "betterniim.defaultLabelWidth"
        static let defaultHeight = "betterniim.defaultLabelHeight"
        static let defaultFont = "betterniim.defaultFont"
        static let showsRulers = "betterniim.showsRulers"
        static let snapping = "betterniim.snapsToGuides"
        static let hasSeenWelcome = "betterniim.hasSeenWelcome"
    }

    /// A blank design sized for the stock that is actually loaded.
    ///
    /// The preferred size is a fallback, not a rule. A new label that the
    /// connected printer cannot print is a dead end the user has to diagnose
    /// themselves, so the loaded roll wins, and failing that the widest preset
    /// the printer can manage.
    public func makeBlankDocument(
        detected: LabelSize? = nil,
        printableWidthMM: Double? = nil
    ) -> LabelDocument {
        var document = LabelDocument(
            name: String(localized: "Untitled label", bundle: .module),
            size: detected ?? Self.size(defaultLabelSize, fittingWidth: printableWidthMM)
        )
        document.defaultFontIdentifier = defaultFontIdentifier
        return document
    }

    /// `size` if the printer can print it, otherwise the nearest preset it can.
    static func size(_ size: LabelSize, fittingWidth limit: Double?) -> LabelSize {
        guard let limit, size.width > limit else { return size }
        // Nearest by area keeps the proportions roughly familiar; falling back
        // to a square of the printable width means there is always an answer.
        let candidates = LabelPreset.common.map(\.size).filter { $0.width <= limit }
        return candidates.min {
            abs($0.width * $0.height - size.width * size.height)
                < abs($1.width * $1.height - size.width * size.height)
        } ?? LabelSize(width: limit, height: size.height)
    }

    /// Render options matching a printer, or a sensible default without one.
    public func renderOptions(for model: PrinterModelInfo?, showsGuides: Bool = false) -> RenderOptions {
        RenderOptions(
            resolution: Resolution(dpi: model?.dpi ?? 203),
            symbolProvider: clipart,
            showsGuides: showsGuides
        )
    }
}

/// Renders label thumbnails, off the main actor and cached.
///
/// The library grid shows dozens of designs; re-rendering each on every scroll
/// would make it stutter, and rendering them all up front would make opening
/// the library slow. This does it once per design and remembers the result.
public actor ThumbnailRenderer {
    public static let shared = ThumbnailRenderer()

    private var cache: [UUID: Data] = [:]
    private var inFlight: [UUID: Task<Data?, Never>] = [:]

    /// Pixels across for a thumbnail. Enough for a grid cell on a 3× display.
    public static let width = 480

    public func thumbnail(for document: LabelDocument) async -> Data? {
        if let cached = cache[document.id] { return cached }
        if let running = inFlight[document.id] { return await running.value }

        let task = Task<Data?, Never> {
            let scale = Double(Self.width) / max(document.renderedSize.width, 1)
            guard let image = try? LabelRenderer.renderPreviewImage(
                document,
                options: RenderOptions(symbolProvider: ClipartCatalog.shared),
                scale: scale
            ) else { return nil }
            return ImageEncoder.pngData(from: image)
        }
        inFlight[document.id] = task
        let result = await task.value
        inFlight[document.id] = nil
        if let result { cache[document.id] = result }
        return result
    }

    public func invalidate(_ id: UUID) {
        cache[id] = nil
    }

    public func clear() {
        cache.removeAll()
    }

    private enum ImageEncoder {
        /// PNG-encode a `CGImage`.
        static func pngData(from image: CGImage) -> Data? {
            LabelKit.ImageLoader.pngData(from: image)
        }
    }
}

extension ImageLoader {
    /// PNG-encode a greyscale preview image.
    ///
    /// The one-bit path in `LabelKit` is for printable output; a thumbnail wants
    /// the anti-aliased preview instead, which is what the editor shows.
    static func pngData(from image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, "public.png" as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
