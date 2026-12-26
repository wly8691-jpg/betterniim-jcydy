import Foundation
import LabelKit
import SwiftData

/// A design in the user's library.
///
/// The design itself is stored as its own encoded document rather than as a
/// graph of SwiftData objects. That keeps one format for saving, syncing,
/// exporting and sharing, and it means a schema change in the store cannot
/// corrupt a label: the document either decodes or it does not.
@Model
public final class SavedLabel {
    /// Matches the document's own identifier.
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var createdAt: Date
    public var modifiedAt: Date
    /// Kept out of the document so the library can sort and filter without
    /// decoding every design.
    public var labelWidth: Double
    public var labelHeight: Double
    public var tags: [String]
    public var templateIdentifier: String?
    public var isFavourite: Bool
    /// Times this design has been printed, for a "recently printed" list.
    public var printCount: Int
    public var lastPrintedAt: Date?

    /// The encoded ``LabelDocument``.
    ///
    /// Stored externally when large: a design with an embedded photograph can
    /// run to megabytes, and inlining that in every row would make opening the
    /// library slow.
    @Attribute(.externalStorage) public var documentData: Data

    /// A rendered thumbnail, so the library grid does not have to re-render
    /// every design on every scroll.
    @Attribute(.externalStorage) public var thumbnailData: Data?

    public init(document: LabelDocument, thumbnailData: Data? = nil) {
        id = document.id
        name = document.name
        createdAt = document.createdAt
        modifiedAt = document.modifiedAt
        labelWidth = document.size.width
        labelHeight = document.size.height
        tags = document.tags
        templateIdentifier = document.templateIdentifier
        isFavourite = false
        printCount = 0
        lastPrintedAt = nil
        documentData = (try? document.encoded()) ?? Data()
        self.thumbnailData = thumbnailData
    }

    /// The design, or `nil` if the stored document cannot be read.
    ///
    /// Optional rather than throwing: the library shows an unreadable design as
    /// a broken row the user can delete, which is better than refusing to open
    /// the library at all.
    public var document: LabelDocument? {
        try? LabelDocument.decoded(from: documentData)
    }

    public var size: LabelSize {
        LabelSize(width: labelWidth, height: labelHeight)
    }

    /// Replace the stored design, keeping the row's own identity.
    public func update(with document: LabelDocument, thumbnailData: Data? = nil) {
        name = document.name
        modifiedAt = Date()
        labelWidth = document.size.width
        labelHeight = document.size.height
        tags = document.tags
        templateIdentifier = document.templateIdentifier
        documentData = (try? document.encoded()) ?? documentData
        if let thumbnailData { self.thumbnailData = thumbnailData }
    }

    public func recordPrint(pages: Int = 1, at date: Date = Date()) {
        printCount += max(1, pages)
        lastPrintedAt = date
    }
}

/// A printer the user has connected to before.
@Model
public final class SavedPrinter {
    /// CoreBluetooth's per-host peripheral identifier.
    @Attribute(.unique) public var identifier: String
    public var name: String
    /// Registry key, e.g. `B1`.
    public var modelKey: String?
    public var serialNumber: String?
    public var lastConnectedAt: Date
    /// Density last used with this printer, remembered per device because the
    /// right setting depends on the stock as much as on the model.
    public var preferredDensity: Int?
    public var preferredLabelWidth: Double?
    public var preferredLabelHeight: Double?

    public init(
        identifier: String,
        name: String,
        modelKey: String? = nil,
        serialNumber: String? = nil
    ) {
        self.identifier = identifier
        self.name = name
        self.modelKey = modelKey
        self.serialNumber = serialNumber
        lastConnectedAt = Date()
        preferredDensity = nil
        preferredLabelWidth = nil
        preferredLabelHeight = nil
    }

    public var preferredLabelSize: LabelSize? {
        guard let width = preferredLabelWidth, let height = preferredLabelHeight else { return nil }
        return LabelSize(width: width, height: height)
    }
}

/// The app's persistent store.
public enum LabelStore {
    public static let schema = Schema([SavedLabel.self, SavedPrinter.self])

    /// Build the container the app runs on.
    ///
    /// - Parameter cloudSyncEnabled: when off, the store is explicitly given no
    ///   CloudKit database. Local-only is a first-class choice here, not a
    ///   degraded one: a school device may have no iCloud account at all, and
    ///   the app has to work identically on it.
    public static func makeContainer(
        cloudSyncEnabled: Bool,
        inMemory: Bool = false
    ) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: cloudSyncEnabled ? .automatic : .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// A container that survives a failure to open the real one.
    ///
    /// If the on-disk store cannot be opened — a schema the build does not
    /// understand, a corrupt file — the app falls back to memory so the user
    /// can still design and print. Losing the library for one launch is bad;
    /// refusing to start is worse.
    public static func makeContainerOrFallback(cloudSyncEnabled: Bool) -> ModelContainer {
        if let container = try? makeContainer(cloudSyncEnabled: cloudSyncEnabled) {
            return container
        }
        if cloudSyncEnabled, let local = try? makeContainer(cloudSyncEnabled: false) {
            return local
        }
        // Force-try is deliberate and last-resort: an in-memory store with a
        // schema the binary itself declares cannot fail for any reason the app
        // could recover from.
        return try! makeContainer(cloudSyncEnabled: false, inMemory: true)
    }
}
