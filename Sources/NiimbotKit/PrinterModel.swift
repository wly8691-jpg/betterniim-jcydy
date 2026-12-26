import Foundation

/// Which edge of the label the print head sweeps along.
///
/// The narrow-format machines (D11, D110, B18, the P-series) mount the head
/// across the tape, so a design has to be rotated 90° clockwise before it is
/// cut into rows. Everything else prints the design as laid out.
public enum PrintDirection: String, Codable, Hashable, Sendable {
    case top
    case left

    /// Whether the design must be rotated before row encoding.
    public var requiresRotation: Bool { self == .left }
}

/// How the print flow differs between model families.
///
/// The families are not marketing groupings; they are the distinct sequences of
/// packets that actually make a page come out. They differ in how page geometry
/// is expressed, whether copies are declared up front or per page, and how the
/// end of a job is detected.
public enum PrintTaskFamily: String, Codable, Hashable, Sendable, CaseIterable {
    /// Original D11. Two-byte page size, completion signalled by page index.
    case d11V1
    /// D110 and relatives. Four-byte page size, explicit quantity, status poll.
    case d110
    /// B1 and relatives. Six-byte page size carrying the copy count, status poll.
    case b1
    /// First-generation B21. Repeats the whole page per copy and polls print-end.
    case b21V1
    /// B21 L2B. Retries page start, and needs the mid-page check line.
    case b21L2B
    /// D110M protocol 4, B1 Pro, B21 Pro. Thirteen-byte page size, speed control.
    case d110mV4
    /// H1S. Nine-byte page size with cut parameters.
    case h1s
}

/// How much confidence BetterNiim can honestly claim for a model.
///
/// Shown in the UI next to the printer name. Nothing is hidden behind a tier —
/// an untested model prints with the same code path a verified one does — but a
/// teacher deciding whether to trust it before a class deserves to know which
/// is which.
public enum SupportTier: String, Codable, Hashable, Sendable, CaseIterable {
    /// Driven against real hardware by this project's end-to-end tests.
    case verified
    /// Reported working by a user; not exercised in this repository's tests.
    case communityReported
    /// Implemented from the protocol, never run against the physical device.
    case untested
    /// Not in the registry at all; running on the generic profile.
    case unknown
}

/// Everything BetterNiim knows about one printer model.
public struct PrinterModelInfo: Hashable, Sendable, Codable {
    /// Stable key, matching the vendor's model name with `_` for spaces.
    public let model: String
    /// Human-readable name for the UI.
    public let displayName: String
    /// Model identifiers this firmware reports. Some models report several.
    public let ids: [UInt16]
    public let dpi: Int
    public let printDirection: PrintDirection
    /// Width of the print head in dots. Bounds the printable width of a label.
    public let printheadPixels: Int
    public let paperTypes: [LabelType]
    public let densityMin: Int
    public let densityMax: Int
    public let densityDefault: Int
    public let printTaskFamily: PrintTaskFamily
    /// Families that override ``printTaskFamily`` for a specific protocol version.
    public let printTaskFamilyByProtocolVersion: [Int: PrintTaskFamily]
    public let supportTier: SupportTier

    /// Where the printhead's window sits across the stock.
    ///
    /// Label stock is often wider than the head that prints on it: NIIMBOT
    /// sells 50 mm labels for a B1 whose head covers 48 mm. This says which
    /// part of the paper is out of reach. Published by the vendor for every
    /// model; 64 of their 80 print centred, 9 leading, 7 trailing.
    public let printAlignment: PrintAlignment

    /// The widest label this model accepts, in millimetres.
    ///
    /// Not always the same as the head: a D11's head covers 15 mm but the
    /// vendor caps labels at 12 mm.
    public let maximumLabelWidthMM: Double?

    /// The longest label this model can print, in millimetres.
    public let maximumLengthMM: Double?

    /// Width of the stock this printer is sold with, in millimetres.
    public let defaultLabelWidthMM: Double?
    /// Height of the stock this printer is sold with, in millimetres.
    public let defaultLabelHeightMM: Double?

    /// Whether the printer can re-measure the gap between labels on command.
    public let supportsCalibration: Bool

    public init(
        model: String,
        displayName: String,
        ids: [UInt16],
        dpi: Int,
        printDirection: PrintDirection,
        printheadPixels: Int,
        paperTypes: [LabelType],
        densityMin: Int,
        densityMax: Int,
        densityDefault: Int,
        printTaskFamily: PrintTaskFamily,
        printTaskFamilyByProtocolVersion: [Int: PrintTaskFamily] = [:],
        supportTier: SupportTier,
        printAlignment: PrintAlignment = .centre,
        maximumLabelWidthMM: Double? = nil,
        maximumLengthMM: Double? = nil,
        defaultLabelSizeMM: (width: Double, height: Double)? = nil,
        supportsCalibration: Bool = true
    ) {
        defaultLabelWidthMM = defaultLabelSizeMM?.width
        defaultLabelHeightMM = defaultLabelSizeMM?.height
        self.printAlignment = printAlignment
        self.maximumLabelWidthMM = maximumLabelWidthMM
        self.maximumLengthMM = maximumLengthMM
        self.supportsCalibration = supportsCalibration
        self.model = model
        self.displayName = displayName
        self.ids = ids
        self.dpi = dpi
        self.printDirection = printDirection
        self.printheadPixels = printheadPixels
        self.paperTypes = paperTypes
        self.densityMin = densityMin
        self.densityMax = densityMax
        self.densityDefault = densityDefault
        self.printTaskFamily = printTaskFamily
        self.printTaskFamilyByProtocolVersion = printTaskFamilyByProtocolVersion
        self.supportTier = supportTier
    }

    /// The valid density range for this model.
    public var densityRange: ClosedRange<Int> { densityMin ... densityMax }

    /// Clamp a density to what this model accepts.
    public func clampDensity(_ value: Int) -> Int {
        min(max(value, densityMin), densityMax)
    }

    /// Widest printable area in millimetres.
    ///
    /// The vendor's published figure where there is one, falling back to what
    /// the head width and resolution imply.
    public var printableWidthMM: Double {
        maximumLabelWidthMM ?? Double(printheadPixels) / Double(dpi) * 25.4
    }

    /// Whether the design's width is the axis that runs across the printhead.
    ///
    /// False on the tape printers, which feed the label sideways: a D11 design
    /// is 30 mm long and 12 mm tall, and it is the *height* that has to fit
    /// inside the head's 12 mm.
    public var headSpansDesignWidth: Bool { printDirection == .top }

    /// The largest a design may be on the axis that crosses the printhead.
    public var printableExtentMM: Double { printableWidthMM }

    /// The widest stock this model can feed, in millimetres.
    ///
    /// Wider than it can print on, and that is the point: a B1 is sold with
    /// 50 mm labels for a 48 mm head. Offering only what the head covers means
    /// refusing to offer the roll in the box, so the stock the vendor ships
    /// with the printer is taken as proof the printer can feed that width.
    public var feedableWidthMM: Double {
        guard let size = defaultLabelSizeMM else { return printableWidthMM }
        let across = headSpansDesignWidth ? size.width : size.height
        return max(printableWidthMM, across)
    }

    /// The stock this printer is sold with, when the vendor publishes it.
    public var defaultLabelSizeMM: (width: Double, height: Double)? {
        guard let defaultLabelWidthMM, let defaultLabelHeightMM else { return nil }
        return (defaultLabelWidthMM, defaultLabelHeightMM)
    }

    /// The print family to use, given the negotiated protocol version.
    public func printTaskFamily(protocolVersion: Int?) -> PrintTaskFamily {
        if let version = protocolVersion,
           let override = printTaskFamilyByProtocolVersion[version] {
            return override
        }
        return printTaskFamily
    }

    /// Whether this model can feed the given stock.
    public func supports(_ labelType: LabelType) -> Bool {
        paperTypes.contains(labelType)
    }

    /// Convert millimetres to dots at this model's resolution.
    public func dots(fromMillimetres mm: Double) -> Int {
        Int((mm / 25.4 * Double(dpi)).rounded())
    }

    /// Convert dots to millimetres at this model's resolution.
    public func millimetres(fromDots dots: Int) -> Double {
        Double(dots) / Double(dpi) * 25.4
    }

    // Custom coding: the JSON stores label types by their stable identifier and
    // protocol versions as string keys, both so the file stays readable to a
    // contributor adding a printer.
    private enum CodingKeys: String, CodingKey {
        case model, displayName, ids, dpi, printDirection, printheadPixels
        case paperTypes, densityMin, densityMax, densityDefault
        case printTaskFamily, printTaskFamilyByProtocolVersion, supportTier
        case printAlignment, supportsCalibration
        case printableWidthMM, maxLengthMM
        case defaultLabelWidthMM, defaultLabelHeightMM
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        model = try container.decode(String.self, forKey: .model)
        displayName = try container.decode(String.self, forKey: .displayName)
        ids = try container.decode([UInt16].self, forKey: .ids)
        dpi = try container.decode(Int.self, forKey: .dpi)
        printDirection = try container.decode(PrintDirection.self, forKey: .printDirection)
        printheadPixels = try container.decode(Int.self, forKey: .printheadPixels)
        densityMin = try container.decode(Int.self, forKey: .densityMin)
        densityMax = try container.decode(Int.self, forKey: .densityMax)
        densityDefault = try container.decode(Int.self, forKey: .densityDefault)
        printTaskFamily = try container.decode(PrintTaskFamily.self, forKey: .printTaskFamily)
        supportTier = try container.decode(SupportTier.self, forKey: .supportTier)

        printAlignment = try container.decodeIfPresent(
            PrintAlignment.self, forKey: .printAlignment
        ) ?? .centre
        maximumLabelWidthMM = try container.decodeIfPresent(Double.self, forKey: .printableWidthMM)
        maximumLengthMM = try container.decodeIfPresent(Double.self, forKey: .maxLengthMM)
        supportsCalibration = try container.decodeIfPresent(
            Bool.self, forKey: .supportsCalibration
        ) ?? true

        defaultLabelWidthMM = try container.decodeIfPresent(
            Double.self, forKey: .defaultLabelWidthMM
        )
        defaultLabelHeightMM = try container.decodeIfPresent(
            Double.self, forKey: .defaultLabelHeightMM
        )

        let paperIdentifiers = try container.decode([String].self, forKey: .paperTypes)
        paperTypes = paperIdentifiers.compactMap(LabelType.init(identifier:))

        let versioned = try container.decodeIfPresent(
            [String: PrintTaskFamily].self,
            forKey: .printTaskFamilyByProtocolVersion
        ) ?? [:]
        printTaskFamilyByProtocolVersion = Dictionary(
            uniqueKeysWithValues: versioned.compactMap { key, value in
                Int(key).map { ($0, value) }
            }
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model, forKey: .model)
        try container.encode(displayName, forKey: .displayName)
        try container.encode(ids, forKey: .ids)
        try container.encode(dpi, forKey: .dpi)
        try container.encode(printDirection, forKey: .printDirection)
        try container.encode(printheadPixels, forKey: .printheadPixels)
        try container.encode(paperTypes.map(\.identifier), forKey: .paperTypes)
        try container.encode(densityMin, forKey: .densityMin)
        try container.encode(densityMax, forKey: .densityMax)
        try container.encode(densityDefault, forKey: .densityDefault)
        try container.encode(printTaskFamily, forKey: .printTaskFamily)
        try container.encode(
            Dictionary(uniqueKeysWithValues: printTaskFamilyByProtocolVersion.map { (String($0.key), $0.value) }),
            forKey: .printTaskFamilyByProtocolVersion
        )
        try container.encode(supportTier, forKey: .supportTier)
        try container.encode(printAlignment, forKey: .printAlignment)
        try container.encode(supportsCalibration, forKey: .supportsCalibration)
        try container.encodeIfPresent(maximumLabelWidthMM, forKey: .printableWidthMM)
        try container.encodeIfPresent(maximumLengthMM, forKey: .maxLengthMM)
        try container.encodeIfPresent(defaultLabelWidthMM, forKey: .defaultLabelWidthMM)
        try container.encodeIfPresent(defaultLabelHeightMM, forKey: .defaultLabelHeightMM)
    }
}

/// Where the printhead's printable window sits across the stock.
public enum PrintAlignment: String, Hashable, Sendable, Codable, CaseIterable {
    /// Flush with the edge the paper is fed against.
    case leading
    /// Centred on the paper path. The common case.
    case centre
    /// Flush with the far edge.
    case trailing
}

extension LabelType {
    /// Look up a label type by its stable identifier.
    public init?(identifier: String) {
        guard let match = LabelType.allCases.first(where: { $0.identifier == identifier }) else {
            return nil
        }
        self = match
    }
}

extension PrinterModelInfo {
    /// The profile used when a printer reports an identifier not in the registry.
    ///
    /// Deliberately permissive: a 203 dpi, 384-dot, top-feeding B1-family
    /// machine is the most common shape, and getting a usable print from an
    /// unknown printer beats refusing to talk to it. The UI labels this clearly
    /// as an unrecognised model.
    public static func generic(id: UInt16) -> PrinterModelInfo {
        PrinterModelInfo(
            model: "UNKNOWN_\(id)",
            displayName: "Unrecognised printer",
            ids: [id],
            dpi: 203,
            printDirection: .top,
            printheadPixels: 384,
            paperTypes: [.withGaps, .black, .continuous, .transparent],
            densityMin: 1,
            densityMax: 5,
            densityDefault: 3,
            printTaskFamily: .b1,
            supportTier: .unknown
        )
    }
}

/// The catalogue of known printers.
///
/// Backed by `printer-models.json`, so adding a printer is a data change that
/// needs no Swift. The file is validated by `PrinterModelRegistryTests`, which
/// fail the build rather than letting a malformed entry reach a user.
public struct PrinterModelRegistry: Sendable {
    public let models: [PrinterModelInfo]

    private let byID: [UInt16: PrinterModelInfo]
    private let byName: [String: PrinterModelInfo]

    /// The registry shipped with this build.
    public static let shared: PrinterModelRegistry = {
        do {
            return try PrinterModelRegistry.loadBundled()
        } catch {
            // The bundled file is validated by tests, so reaching here means the
            // resource was stripped from the build. Continue with an empty
            // registry: every printer falls back to the generic profile and
            // still prints, rather than the app failing to launch.
            return PrinterModelRegistry(models: [])
        }
    }()

    public init(models: [PrinterModelInfo]) {
        self.models = models.sorted { $0.model < $1.model }

        // A handful of identifiers are claimed by more than one model — 256 is
        // reported by the A8, the B3S and the JCB3S alike. Resolution is
        // first-wins over the name-sorted list, which makes the choice stable
        // across builds; `ambiguousIDs` exposes the collisions for the
        // diagnostics view rather than hiding them.
        var ids: [UInt16: PrinterModelInfo] = [:]
        for model in self.models {
            for id in model.ids where ids[id] == nil {
                ids[id] = model
            }
        }
        byID = ids
        byName = Dictionary(self.models.map { ($0.model, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Look up by the identifier the printer reports, falling back to a generic profile.
    public func model(forID id: UInt16) -> PrinterModelInfo {
        byID[id] ?? .generic(id: id)
    }

    /// Look up by identifier, without falling back.
    public func knownModel(forID id: UInt16) -> PrinterModelInfo? {
        byID[id]
    }

    /// Look up by stable model key, e.g. `"B1"`.
    public func model(named name: String) -> PrinterModelInfo? {
        byName[name]
    }

    /// Models whose advertised BLE name would begin with this prefix.
    ///
    /// Used to filter discovery: NIIMBOT devices advertise as their model name
    /// followed by a serial, so a `B1-` prefix identifies a B1.
    public func models(matchingAdvertisedName name: String) -> [PrinterModelInfo] {
        let upper = name.uppercased()
        return models.filter { candidate in
            let key = candidate.model.replacingOccurrences(of: "_", with: "")
            return upper.hasPrefix(key) || upper.hasPrefix(candidate.model)
        }
        // Longest match first: "B21_PRO" must win over "B21" for "B21PRO-1234".
        .sorted { $0.model.count > $1.model.count }
    }

    /// Best guess at the model behind an advertised BLE name.
    public func model(matchingAdvertisedName name: String) -> PrinterModelInfo? {
        models(matchingAdvertisedName: name).first
    }

    /// Identifiers claimed by more than one model, with the models claiming them.
    public var ambiguousIDs: [UInt16: [String]] {
        var counts: [UInt16: [String]] = [:]
        for model in models {
            for id in model.ids { counts[id, default: []].append(model.model) }
        }
        return counts.filter { $0.value.count > 1 }
    }

    /// Models at a given confidence tier.
    public func models(tier: SupportTier) -> [PrinterModelInfo] {
        models.filter { $0.supportTier == tier }
    }

    // MARK: - Loading

    private struct RegistryFile: Decodable {
        let schemaVersion: Int
        let models: [PrinterModelInfo]
    }

    /// The schema version this build understands.
    public static let supportedSchemaVersion = 1

    public static func loadBundled() throws -> PrinterModelRegistry {
        guard let url = Bundle.module.url(forResource: "printer-models", withExtension: "json") else {
            throw RegistryError.resourceMissing
        }
        return try load(data: Data(contentsOf: url))
    }

    public static func load(data: Data) throws -> PrinterModelRegistry {
        let file = try JSONDecoder().decode(RegistryFile.self, from: data)
        guard file.schemaVersion == supportedSchemaVersion else {
            throw RegistryError.unsupportedSchemaVersion(
                found: file.schemaVersion,
                supported: supportedSchemaVersion
            )
        }
        return PrinterModelRegistry(models: file.models)
    }

    public enum RegistryError: Error, Hashable, Sendable {
        case resourceMissing
        case unsupportedSchemaVersion(found: Int, supported: Int)
    }
}
