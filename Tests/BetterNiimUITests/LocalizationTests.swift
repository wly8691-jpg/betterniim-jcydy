import Foundation
import Testing

@testable import BetterNiimUI

/// The string catalogues, checked as data.
///
/// A missing translation does not fail a build or a UI test — the app quietly
/// shows English to a French reader, which is the failure mode this is here to
/// catch. The catalogue is read from source rather than from the bundle so the
/// test says which key is missing, not merely that something is.
@Suite("Localization")
struct LocalizationTests {
    private struct Catalogue: Decodable {
        struct Entry: Decodable {
            struct Localization: Decodable {
                struct Unit: Decodable {
                    var state: String?
                    var value: String
                }

                struct Variations: Decodable {
                    var plural: [String: [String: Unit]]?
                }

                var stringUnit: Unit?
                var variations: Variations?

                /// Every translated form this entry offers.
                var values: [String] {
                    var found = stringUnit.map { [$0.value] } ?? []
                    for form in variations?.plural?.values ?? [:].values {
                        found.append(contentsOf: form.values.map(\.value))
                    }
                    return found
                }
            }

            var localizations: [String: Localization]?
        }

        var sourceLanguage: String
        var strings: [String: Entry]
    }

    private static func load(_ relativePath: String) throws -> Catalogue {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // BetterNiimUITests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // repository root
        let url = root.appending(path: relativePath)
        return try JSONDecoder().decode(Catalogue.self, from: Data(contentsOf: url))
    }

    private static let catalogues = [
        "Sources/BetterNiimUI/Resources/Localizable.xcstrings",
        "Sources/StencilKit/Resources/Localizable.xcstrings",
    ]

    @Test("Every string is offered in French", arguments: catalogues)
    func everyStringIsTranslated(path: String) throws {
        let catalogue = try Self.load(path)
        #expect(catalogue.sourceLanguage == "en")

        var missing: [String] = []
        for (key, entry) in catalogue.strings {
            guard !key.isEmpty else { continue }
            let french = entry.localizations?["fr"]
            if french == nil || french!.values.allSatisfy(\.isEmpty) {
                missing.append(key)
            }
        }
        #expect(
            missing.isEmpty,
            "\(missing.count) untranslated: \(missing.sorted().prefix(5).joined(separator: " | "))"
        )
    }

    @Test("No French string is left as its English key", arguments: catalogues)
    func nothingIsAPassthrough(path: String) throws {
        // A translation identical to the key is usually a placeholder someone
        // meant to come back to. Words that are genuinely the same in both
        // languages are listed, so adding one is a decision rather than a slip.
        let sameInBoth: Set<String> = [
            // Words French spells the same. Listed one by one so that adding
            // one is a decision somebody made, not a translation nobody made.
            "BetterNiim", "Chevrons", "Conversion", "Date", "Dimensions",
            "Ellipse", "Licence", "Licences", "OK", "Orientation", "Photo",
            "Portrait", "Position", "Rectangle", "Roses", "Rotation", "Ticket",
            "Transparent", "Triangle", "X", "Y", "Zigzag", "v%lld",
        ]
        let catalogue = try Self.load(path)

        var suspicious: [String] = []
        for (key, entry) in catalogue.strings {
            guard let french = entry.localizations?["fr"] else { continue }
            guard !sameInBoth.contains(key) else { continue }
            if french.values.contains(key) { suspicious.append(key) }
        }
        #expect(
            suspicious.isEmpty,
            "\(suspicious.count) untranslated in place: \(suspicious.sorted().prefix(8).joined(separator: " | "))"
        )
    }

    @Test("A translation keeps every format specifier the original has", arguments: catalogues)
    func formatSpecifiersSurvive(path: String) throws {
        // Losing one crashes at format time; adding one reads uninitialised
        // memory. Positional forms are used where the order differs, so the
        // count is what has to match, not the sequence.
        let catalogue = try Self.load(path)
        let specifier = /%(\d+\$)?(lld|ld|d|@|f|\.\df)/

        for (key, entry) in catalogue.strings {
            let expected = key.matches(of: specifier).count
            guard expected > 0, let french = entry.localizations?["fr"] else { continue }
            for value in french.values {
                let found = value.matches(of: specifier).count
                #expect(found == expected, "\(key.debugDescription): \(expected) vs \(found)")
            }
        }
    }

    @Test("French typography uses the spaces French typography uses")
    func frenchSpacing() throws {
        // A plain space before ? ! : is an anglicism a French teacher notices.
        let catalogue = try Self.load(Self.catalogues[0])
        var wrong: [String] = []
        for (_, entry) in catalogue.strings {
            for value in entry.localizations?["fr"]?.values ?? [String]() {
                for punctuation in ["?", "!", ":", ";"] {
                    if value.contains(" \(punctuation)") { wrong.append(value) }
                }
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count) with a plain space: \(wrong.prefix(3).joined(separator: " | "))")
    }

    @Test("The catalogue is big enough to be the whole interface")
    func itIsComplete() throws {
        let catalogue = try Self.load(Self.catalogues[0])
        #expect(catalogue.strings.count > 350, "only \(catalogue.strings.count) strings")
    }
}
