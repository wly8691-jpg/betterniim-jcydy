import Foundation
import Testing

@testable import StencilKit

@Suite("Searching in French")
struct FrenchSearchTests {
    private var catalogue: ClipartCatalog { .shared }

    @Test("Accents are optional in both directions")
    func folding() {
        #expect(FrenchSearchIndex.fold("Élève") == FrenchSearchIndex.fold("eleve"))
        #expect(FrenchSearchIndex.fold("CAFÉ") == "cafe")
        #expect(FrenchSearchIndex.fold("dog") == "dog")
    }

    @Test("The bundled index has both halves")
    func indexLoads() {
        let index = FrenchSearchIndex.bundled()
        #expect(index.terms.count > 3000, "Unicode names for the emoji")
        #expect(index.lexicon.count > 500, "a lexicon for the icon sets")
        #expect(index.lexicon.keys.allSatisfy { $0 == FrenchSearchIndex.fold($0) })
    }

    @Test(
        "A French word finds the icon named in English",
        arguments: [
            ("chien", "dog"), ("chat", "cat"), ("ciseaux", "scissors"),
            ("pomme", "apple"), ("livre", "book"), ("crayon", "pencil"),
            ("maison", "hous"), ("etoile", "star"), ("coeur", "heart"),
            ("horloge", "clock"), ("appareil photo", "camera"),
        ]
    )
    func findsInFrench(french: String, english: String) throws {
        let results = catalogue.search(french, limit: 40, inFrench: true)
        #expect(!results.isEmpty, "\(french) found nothing")
        #expect(
            results.contains { entry in
                (entry.name + " " + entry.id + " " + entry.tags.joined(separator: " "))
                    .lowercased()
                    .contains(english)
            },
            "\(french) did not find anything matching \(english)"
        )
    }

    @Test("Accents are not required to search", arguments: ["étoile", "etoile", "ÉTOILE"])
    func accentsOptional(query: String) {
        #expect(!catalogue.search(query, limit: 20, inFrench: true).isEmpty)
    }

    @Test("A word both languages share resolves the way the reader is reading")
    func sharedSpelling() {
        // "chat" is a cat in French and a speech bubble in English, and there
        // are 111 of the latter in the catalogue against six of the former.
        func topIDs(french: Bool) -> [String] {
            catalogue.search("chat", limit: 12, inFrench: french).map(\.id)
        }
        #expect(topIDs(french: true).contains { $0.contains("cat") })
        #expect(topIDs(french: false).contains { $0.contains("chat") })
    }

    @Test("Emoji carry their Unicode French names")
    func emojiNamedInFrench() {
        // Not a translation: this is the name Unicode itself publishes.
        let gorilla = catalogue.search("gorille", limit: 20, inFrench: true)
        #expect(gorilla.contains { $0.id == "openmoji/1F98D" })

        let strawberry = catalogue.search("fraise", limit: 20, inFrench: true)
        #expect(strawberry.contains { $0.id.hasPrefix("openmoji/") })
    }

    @Test("English search is unchanged")
    func englishStillWorks() {
        // The French expansion must widen a query, never redirect it.
        for query in ["dog", "scissors", "book open", "lucide/book", "star"] {
            #expect(
                !catalogue.search(query, limit: 20, inFrench: false).isEmpty,
                "\(query) found nothing"
            )
        }
        let dogs = catalogue.search("dog", limit: 50, inFrench: false)
        #expect(dogs.contains { $0.id.contains("dog") })
    }

    @Test("A second word still narrows the results")
    func twoWordsNarrow() {
        let one = catalogue.search("chien", limit: 200, inFrench: true).count
        let two = catalogue.search("chien chat", limit: 200, inFrench: true).count
        #expect(two <= one)
    }

    @Test("Nonsense finds nothing rather than everything")
    func nonsense() {
        #expect(catalogue.search("qwertyuiopzxcvb", limit: 20, inFrench: true).isEmpty)
    }
}

@Suite("Artwork topics")
struct ClipartTopicTests {
    private var catalogue: ClipartCatalog { .shared }

    @Test("Every drawing has a topic")
    func everyEntryHasATopic() {
        #expect(catalogue.entries.allSatisfy { !$0.topic.isEmpty })
    }

    @Test("Topics are usable rather than upstream's own")
    func topicsAreBalanced() throws {
        let topics = catalogue.topics
        #expect(topics.count >= 12 && topics.count <= 24, "got \(topics.count) topics")

        // The failure this replaces: one upstream bucket held 28% of the
        // catalogue and several held under ten icons.
        let total = catalogue.count
        for topic in topics {
            let share = Double(catalogue.entries(inTopic: topic).count) / Double(total)
            #expect(share < 0.20, "\(topic) holds \(Int(share * 100))% of the catalogue")
        }
    }

    @Test("The catch-all sorts last however big it is")
    func otherSortsLast() {
        #expect(catalogue.topics.last == "other")
    }

    @Test("Topics partition the catalogue exactly")
    func topicsPartition() {
        let counted = catalogue.topics.reduce(0) { $0 + catalogue.entries(inTopic: $1).count }
        #expect(counted == catalogue.count)
    }
}

@Suite("The French lexicon earns its place")
struct FrenchLexiconTests {
    private var catalogue: ClipartCatalog { .shared }

    @Test("Every French word maps to something the catalogue actually contains")
    func noDeadEntries() {
        // An entry pointing at a word no drawing uses can never fire. Thirteen
        // per cent of the lexicon was like that: honest-looking, and inert.
        //
        // Checked against a vocabulary set rather than by running a thousand
        // searches over nineteen thousand drawings, which takes minutes.
        var vocabulary = Set<String>()
        for entry in catalogue.entries {
            vocabulary.formUnion(entry.tags.map { $0.lowercased() })
            vocabulary.formUnion(entry.name.lowercased().split(separator: " ").map(String.init))
            vocabulary.formUnion(
                entry.id.lowercased().split(whereSeparator: { $0 == "/" || $0 == "-" }).map(String.init)
            )
        }

        let index = FrenchSearchIndex.bundled()
        let dead = index.lexicon
            .filter { _, english in english.allSatisfy { !vocabulary.contains($0) } }
            .keys
            .sorted()
        #expect(
            dead.isEmpty,
            "\(dead.count) entries match nothing: \(dead.prefix(8).joined(separator: " | "))"
        )
    }

    @Test("A French word finds the same drawings its English meaning does")
    func agreesWithEnglish() {
        // The lexicon is a translation, so searching either language should
        // land in the same place.
        for (french, english) in [("chien", "dog"), ("ciseaux", "scissors"), ("crayon", "pencil")] {
            let fr = Set(catalogue.search(french, limit: 20, inFrench: true).map(\.id))
            let en = Set(catalogue.search(english, limit: 20, inFrench: false).map(\.id))
            #expect(!fr.isDisjoint(with: en), "\(french) and \(english) found nothing in common")
        }
    }

    @Test("A word is never mapped to its own opposite")
    func plantIsAPlant() {
        // "plante" is a plant. Only "plante du pied" is the sole of a foot, and
        // an automatic pass had mapped it there.
        let results = catalogue.search("plante", limit: 20, inFrench: true)
        #expect(!results.isEmpty)
        // Tags as well as names: the catalogue's plants are called apple,
        // broccoli and clover, and it is the tag that says they are plants.
        #expect(
            results.contains { entry in
                (entry.name + entry.id + entry.tags.joined()).lowercased().contains("plant")
            },
            "searching for a plant should find a plant"
        )
    }
}
