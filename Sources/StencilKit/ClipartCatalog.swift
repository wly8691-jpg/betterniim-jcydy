import Foundation
import LabelKit

/// A source the clipart was assembled from, and its licence.
///
/// Carried in the catalogue rather than only in a document, because the app
/// shows these under Settings → About → Artwork licences and the obligation to
/// attribute travels with the drawings.
public struct ClipartSet: Codable, Hashable, Sendable, Identifiable {
    /// Short key used as the first component of every icon identifier.
    public var id: String
    public var name: String
    public var licence: String
    public var licenceURL: String
    public var homepage: String
    /// Whether the set's drawings are outlines to stroke rather than shapes to fill.
    public var isStroked: Bool
    public var iconCount: Int

    public init(
        id: String,
        name: String,
        licence: String,
        licenceURL: String,
        homepage: String,
        isStroked: Bool,
        iconCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.licence = licence
        self.licenceURL = licenceURL
        self.homepage = homepage
        self.isStroked = isStroked
        self.iconCount = iconCount
    }
}

/// One drawing in the catalogue.
public struct ClipartEntry: Codable, Hashable, Sendable, Identifiable {
    /// `set/name`, e.g. `lucide/book-open`.
    public var id: String
    /// Human-readable name, e.g. "Book Open".
    public var name: String
    /// Search terms, lower-cased.
    public var tags: [String]
    /// The upstream set's own grouping. Kept for provenance, not for browsing.
    public var category: String
    /// The grouping shown in the browser.
    ///
    /// Assigned by BetterNiim rather than taken from upstream: between them the
    /// four icon sets put 28% of the catalogue in "General" and offered topics
    /// called "Component" and "Cursors". See Tools/cliparttopics.
    public var topic: String
    /// Whether this drawing is stroked rather than filled.
    public var isStroked: Bool
    /// Stroke width in the drawing's own coordinate space.
    public var strokeWidth: Double
    /// The drawing's coordinate box: `[x, y, width, height]`.
    public var viewBox: [Double]
    /// Byte offset of the path data in the blob.
    public var offset: Int
    /// Byte length of the path data.
    public var length: Int

    public init(
        id: String,
        name: String,
        tags: [String],
        category: String,
        topic: String = "other",
        isStroked: Bool,
        strokeWidth: Double,
        viewBox: [Double],
        offset: Int,
        length: Int
    ) {
        self.id = id
        self.name = name
        self.tags = tags
        self.category = category
        self.topic = topic
        self.isStroked = isStroked
        self.strokeWidth = strokeWidth
        self.viewBox = viewBox
        self.offset = offset
        self.length = length
    }

    public var setIdentifier: String {
        String(id.prefix(while: { $0 != "/" }))
    }

    public var box: LabelRect {
        guard viewBox.count == 4 else { return LabelRect(x: 0, y: 0, width: 24, height: 24) }
        return LabelRect(x: viewBox[0], y: viewBox[1], width: viewBox[2], height: viewBox[3])
    }
}

/// The bundled clipart, searchable and resolvable to outlines.
///
/// The index and the outlines are stored apart on purpose. A teacher searching
/// "book" needs names and tags for fifteen thousand drawings, and needs them
/// immediately; they need the actual geometry for the four they look at. The
/// index is a few megabytes of JSON read once; the outlines are a blob that is
/// memory-mapped and read by offset, so nothing is parsed until it is drawn.
public final class ClipartCatalog: @unchecked Sendable {
    public struct Index: Codable, Sendable {
        public var schemaVersion: Int
        public var sets: [ClipartSet]
        public var entries: [ClipartEntry]

        public init(schemaVersion: Int, sets: [ClipartSet], entries: [ClipartEntry]) {
            self.schemaVersion = schemaVersion
            self.sets = sets
            self.entries = entries
        }
    }

    public static let supportedSchemaVersion = 1

    public private(set) var sets: [ClipartSet]
    public private(set) var entries: [ClipartEntry]

    private let pathData: Data
    private let entriesByID: [String: ClipartEntry]

    /// Search terms per entry, precomputed once.
    private let searchTerms: [String: [String]]

    /// French search support: see ``FrenchSearchIndex``.
    private let french: FrenchSearchIndex

    private let cacheLock = NSLock()
    private var pathCache: [String: VectorPath] = [:]

    /// How many parsed outlines to keep.
    ///
    /// A browser scrolling a grid of icons parses a few hundred; keeping them
    /// costs a little memory and saves re-parsing on every scroll frame. Beyond
    /// that the cache is cleared wholesale rather than evicted one at a time,
    /// which is cruder but has no bookkeeping cost on the common path.
    public static let pathCacheLimit = 2048

    public init(index: Index, pathData: Data, french: FrenchSearchIndex = .empty) {
        self.french = french
        sets = index.sets
        entries = index.entries
        self.pathData = pathData
        entriesByID = Dictionary(index.entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        searchTerms = Dictionary(
            index.entries.map { entry in
                var terms = entry.tags
                terms.append(entry.name.lowercased())
                // Neither the upstream category nor the topic is a search term.
                // Bootstrap files a great many icons under "Home", so treating
                // that as a term made searching for a house return every basket
                // and arrow in that category ahead of the actual houses. The
                // topic picker is how you browse by subject.
                terms.append(contentsOf: entry.name.lowercased().split(separator: " ").map(String.init))
                // The identifier itself, so searching "book-open" or
                // "lucide/book" finds what the user is plainly asking for.
                terms.append(entry.id.lowercased())
                terms.append(entry.id.lowercased().split(separator: "/").last.map(String.init) ?? "")
                return (entry.id, Array(Set(terms.map(FrenchSearchIndex.fold))))
            },
            uniquingKeysWith: { a, _ in a }
        )
    }

    /// An empty catalogue, for tests and for a build with no artwork bundled.
    public static let empty = ClipartCatalog(
        index: Index(schemaVersion: supportedSchemaVersion, sets: [], entries: []),
        pathData: Data()
    )

    /// The catalogue shipped with this build.
    ///
    /// Falls back to empty rather than trapping: a build without the generated
    /// artwork still designs and prints labels, it just offers no clipart.
    public static let shared: ClipartCatalog = {
        (try? loadBundled()) ?? .empty
    }()

    public enum CatalogError: Error, Hashable, Sendable {
        case resourceMissing
        case unsupportedSchemaVersion(found: Int, supported: Int)
    }

    public static func loadBundled() throws -> ClipartCatalog {
        guard let indexURL = Bundle.module.url(forResource: "clipart-index", withExtension: "json"),
              let blobURL = Bundle.module.url(forResource: "clipart-paths", withExtension: "bin")
        else { throw CatalogError.resourceMissing }

        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: indexURL))
        guard index.schemaVersion == supportedSchemaVersion else {
            throw CatalogError.unsupportedSchemaVersion(
                found: index.schemaVersion, supported: supportedSchemaVersion
            )
        }
        // Mapped rather than read: the blob is tens of megabytes and only a few
        // kilobytes of it are ever touched in a session.
        let blob = try Data(contentsOf: blobURL, options: .mappedIfSafe)
        return ClipartCatalog(index: index, pathData: blob, french: .bundled())
    }

    // MARK: - Lookup

    public var count: Int { entries.count }
    public var isEmpty: Bool { entries.isEmpty }

    public func entry(for identifier: String) -> ClipartEntry? {
        entriesByID[identifier]
    }

    /// Every category present, in alphabetical order.
    public var categories: [String] {
        Array(Set(entries.map(\.category))).sorted()
    }

    /// The topics shown in the browser, most populated first.
    public var topics: [String] {
        var counts: [String: Int] = [:]
        for entry in entries { counts[entry.topic, default: 0] += 1 }
        // "other" is a bucket, not a subject, so it sits at the end whatever
        // its size rather than leading the list.
        return counts.keys.sorted {
            if ($0 == "other") != ($1 == "other") { return $1 == "other" }
            return counts[$0, default: 0] != counts[$1, default: 0]
                ? counts[$0, default: 0] > counts[$1, default: 0]
                : $0 < $1
        }
    }

    public func entries(inTopic topic: String) -> [ClipartEntry] {
        entries.filter { $0.topic == topic }
    }

    public func entries(inCategory category: String) -> [ClipartEntry] {
        entries.filter { $0.category == category }
    }

    public func entries(inSet setIdentifier: String) -> [ClipartEntry] {
        entries.filter { $0.setIdentifier == setIdentifier }
    }

    /// The raw path definition for an entry.
    public func pathDefinition(for identifier: String) -> String? {
        guard let entry = entriesByID[identifier],
              entry.offset >= 0,
              entry.length > 0,
              entry.offset + entry.length <= pathData.count
        else { return nil }
        let slice = pathData.subdata(in: entry.offset ..< (entry.offset + entry.length))
        return String(data: slice, encoding: .utf8)
    }

    // MARK: - Search

    /// Find drawings matching a query.
    ///
    /// Every whitespace-separated word must match some term, as a prefix. That
    /// makes "red app" find "red apple" and makes a two-word query narrow rather
    /// than widen, which is what someone typing a second word intends.
    /// - Parameter inFrench: whether to search in French as well as English.
    ///
    ///   Off outside a French-speaking device, and deliberately so. Turning it
    ///   on everywhere would quietly change English results: "chat" would start
    ///   returning cats alongside the speech bubbles, and "pain" the bread. The
    ///   French index is a second language, not a wider net.
    ///
    ///   When on, Unicode's French emoji names are searched too, and what a
    ///   French word *means* outranks the word itself — there are 111 icons
    ///   whose name contains "chat" and six cats, so without that a French
    ///   teacher looking for a cat gets a page of speech bubbles.
    public func search(
        _ query: String,
        limit: Int = 200,
        inFrench: Bool = Locale.current.language.languageCode?.identifier == "fr"
    ) -> [ClipartEntry] {
        // Hyphens and underscores separate words in icon names, so a query
        // typed as "book-open" should behave like "book open" — and still match
        // the identifier, which is kept as a term in its own right.
        let words = query
            .split(whereSeparator: { $0.isWhitespace })
            .map { FrenchSearchIndex.fold(String($0)) }
            .filter { !$0.isEmpty }

        guard !words.isEmpty else { return Array(entries.prefix(limit)) }

        // Each typed word becomes the word itself plus anything French says it
        // means, and a word matches if *any* of those do. So "chien" finds the
        // icon called Dog, while an English query is completely unaffected.
        //
        // The bonus carries the preference: in French, a translation beats a
        // literal match on the same spelling, which is the difference between
        // "chat" showing cats and showing speech bubbles.
        let alternatives: [[(word: String, bonus: Int)]] = words.map { word in
            guard inFrench else { return [(word: word, bonus: 1)] }
            let translations = (french.lexicon[word] ?? []).map { (word: $0, bonus: 1) }
            return [(word: word, bonus: 0)] + translations
        }

        var scored: [(entry: ClipartEntry, score: Int)] = []
        scored.reserveCapacity(min(limit * 4, entries.count))

        for entry in entries {
            guard let english = searchTerms[entry.id] else { continue }
            // Two arrays rather than one concatenated: the French half is only
            // consulted in French, and building a merged list per entry per
            // keystroke would allocate nineteen thousand arrays a search.
            let terms = inFrench ? (french.terms[entry.id] ?? []) : []
            var total = 0
            var matchedAll = true

            for options in alternatives {
                var best = 0
                func consider(_ term: String) {
                    for option in options {
                        let word = option.word
                        // Scaled so the bonus never outweighs match quality: an
                        // exact match always beats a prefix, whatever language.
                        if term == word {
                            best = max(best, 30 + option.bonus)
                        } else if term.hasPrefix(word) {
                            best = max(best, 20 + option.bonus)
                        } else if term.contains(word) {
                            best = max(best, 10 + option.bonus)
                        }
                    }
                }
                for term in english { consider(term) }
                for term in terms { consider(term) }
                if best == 0 {
                    matchedAll = false
                    break
                }
                total += best
            }

            if matchedAll { scored.append((entry, total)) }
        }

        return scored
            .sorted { lhs, rhs in
                // Better matches first; ties broken by name so results are stable
                // between launches rather than reordering on every search.
                lhs.score != rhs.score ? lhs.score > rhs.score : lhs.entry.id < rhs.entry.id
            }
            .prefix(limit)
            .map(\.entry)
    }

    /// Clear the parsed-outline cache.
    public func clearCache() {
        cacheLock.lock()
        pathCache.removeAll(keepingCapacity: false)
        cacheLock.unlock()
    }
}

// MARK: - SymbolProviding

extension ClipartCatalog: SymbolProviding {
    public func contains(_ identifier: String) -> Bool {
        entriesByID[identifier] != nil
    }

    /// The outline for an identifier, parsed on first use and then cached.
    public func path(for identifier: String) -> VectorPath? {
        cacheLock.lock()
        if let cached = pathCache[identifier] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        guard let entry = entriesByID[identifier],
              let definition = pathDefinition(for: identifier),
              let segments = try? SVGPathParser.parse(definition)
        else { return nil }

        let path = VectorPath(segments: segments, viewBox: entry.box, fillRule: .nonZero)

        cacheLock.lock()
        if pathCache.count >= Self.pathCacheLimit { pathCache.removeAll(keepingCapacity: true) }
        pathCache[identifier] = path
        cacheLock.unlock()

        return path
    }

    /// Whether a drawing should be stroked rather than filled.
    public func isStroked(_ identifier: String) -> Bool {
        entriesByID[identifier]?.isStroked ?? false
    }

    /// A ``SymbolContent`` configured the way this drawing expects to be drawn.
    ///
    /// Using this rather than constructing `SymbolContent` by hand is what keeps
    /// a stroke-drawn icon from printing as a solid blob.
    public func symbolContent(for identifier: String) -> SymbolContent? {
        guard let entry = entriesByID[identifier] else { return nil }
        // The source stroke width is in the drawing's own units; convert it to
        // millimetres against a nominal 10 mm drawing so it looks right at the
        // size clipart is normally placed.
        let scale = entry.box.width > 0 ? 10.0 / entry.box.width : 1
        return SymbolContent(
            identifier: identifier,
            isFilled: !entry.isStroked,
            strokeWidth: max(0.2, entry.strokeWidth * scale),
            preservesAspectRatio: true
        )
    }
}
