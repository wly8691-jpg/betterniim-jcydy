import Foundation

/// What the artwork catalogue needs in order to be searched in French.
///
/// The catalogue is named in English, because the icon sets it draws from are.
/// A French-speaking teacher typing `ciseaux` should still find the scissors,
/// and the two halves of the catalogue need different answers for that:
///
/// - The OpenMoji entries are keyed by Unicode codepoint, so Unicode's own CLDR
///   annotations name them in French exactly. Those go in ``terms``, attached
///   per entry, and are authoritative rather than translated.
/// - The icon sets are named in English UI vocabulary. Translating fourteen
///   thousand names would be neither accurate nor much use; what a teacher
///   types is a few hundred everyday words. Those go in ``lexicon``, which
///   expands a French query into the English terms already in the index.
///
/// Everything on both sides is accent-folded, so `élève` and `eleve` behave
/// identically — a teacher typing quickly should not have to reach for an
/// accent to find a drawing.
public struct FrenchSearchIndex: Sendable {
    /// Entry identifier to its French search terms.
    public let terms: [String: [String]]
    /// A folded French word to the English words it should also match.
    public let lexicon: [String: [String]]

    public static let empty = FrenchSearchIndex(terms: [:], lexicon: [:])

    public init(terms: [String: [String]], lexicon: [String: [String]]) {
        self.terms = terms
        self.lexicon = lexicon
    }

    /// Lowercase and strip accents.
    ///
    /// Applied to both the index and the query, so the two always agree.
    public static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    }

    // MARK: - Loading

    private struct Payload: Decodable {
        var schemaVersion: Int
        var terms: [String: [String]]
        var lexicon: [String: [String]]
    }

    /// Load from the bundled resource, or an empty index if it is missing.
    ///
    /// A missing file degrades search to English rather than failing: an app
    /// that will not start because a search aid is absent is worse than one
    /// that finds slightly less.
    public static func bundled() -> FrenchSearchIndex {
        guard let url = Bundle.module.url(forResource: "clipart-fr", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else { return .empty }
        return FrenchSearchIndex(terms: payload.terms, lexicon: payload.lexicon)
    }
}
