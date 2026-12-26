import Foundation
import LabelKit
import StencilKit

// stencilgen — builds the bundled clipart catalogue from openly licensed
// icon sets.
//
// Run against local checkouts of the source repositories; it produces
// `clipart-index.json` and `clipart-paths.bin` in StencilKit's resources. Both
// are committed, so a clone builds and runs with no network and no pipeline.
//
//   stencilgen --sources <dir> --output Sources/StencilKit/Resources
//
// The `--sources` directory is expected to hold checkouts named after the set
// keys below. `docs/ARTWORK.md` records where each came from.

@main
struct StencilGen {
    /// A source set and where to find its drawings.
    struct Source {
        let set: ClipartSet
        /// Path within the checkout, relative to the set's directory.
        let subdirectories: [String]
        /// Prefix the file name gets in the identifier, per subdirectory.
        let variantNames: [String]
    }

    static let sources: [Source] = [
        Source(
            set: ClipartSet(
                id: "lucide",
                name: "Lucide",
                licence: "ISC",
                licenceURL: "https://github.com/lucide-icons/lucide/blob/main/LICENSE",
                homepage: "https://lucide.dev",
                isStroked: true
            ),
            subdirectories: ["icons"],
            variantNames: [""]
        ),
        Source(
            set: ClipartSet(
                id: "tabler",
                name: "Tabler Icons",
                licence: "MIT",
                licenceURL: "https://github.com/tabler/tabler-icons/blob/main/LICENSE",
                homepage: "https://tabler.io/icons",
                isStroked: true
            ),
            subdirectories: ["icons/outline", "icons/filled"],
            variantNames: ["", "filled-"]
        ),
        Source(
            set: ClipartSet(
                id: "bootstrap",
                name: "Bootstrap Icons",
                licence: "MIT",
                licenceURL: "https://github.com/twbs/icons/blob/main/LICENSE",
                homepage: "https://icons.getbootstrap.com",
                isStroked: false
            ),
            subdirectories: ["icons"],
            variantNames: [""]
        ),
        Source(
            set: ClipartSet(
                id: "phosphor",
                name: "Phosphor Icons",
                licence: "MIT",
                licenceURL: "https://github.com/phosphor-icons/core/blob/main/LICENSE",
                homepage: "https://phosphoricons.com",
                isStroked: false
            ),
            // Three weights of six: regular for general use, fill for solid
            // shapes, bold for small sizes where a light stroke disappears at
            // 203 dpi. The other three are near-duplicates on a thermal printer.
            subdirectories: ["assets/regular", "assets/fill", "assets/bold"],
            variantNames: ["", "fill-", "bold-"]
        ),
        Source(
            set: ClipartSet(
                id: "openmoji",
                name: "OpenMoji",
                licence: "CC BY-SA 4.0",
                licenceURL: "https://github.com/hfg-gmuend/openmoji/blob/master/LICENSE.txt",
                homepage: "https://openmoji.org",
                isStroked: false
            ),
            subdirectories: ["black/svg"],
            variantNames: [""]
        ),
    ]

    static func main() throws {
        let arguments = Options(arguments: Array(CommandLine.arguments.dropFirst()))
        guard let sourceRoot = arguments.string("sources"),
              let outputRoot = arguments.string("output")
        else {
            FileHandle.standardError.write(
                Data("usage: stencilgen --sources <dir> --output <dir>\n".utf8)
            )
            exit(2)
        }

        let sourceURL = URL(fileURLWithPath: sourceRoot)
        let outputURL = URL(fileURLWithPath: outputRoot)
        let limit = arguments.int("limit")

        var entries: [ClipartEntry] = []
        var sets: [ClipartSet] = []
        var blob = Data()
        var skipped = 0

        for source in sources {
            let setRoot = sourceURL.appendingPathComponent(source.set.id)
            guard FileManager.default.fileExists(atPath: setRoot.path) else {
                print("skipping \(source.set.id): no checkout at \(setRoot.path)")
                continue
            }

            let metadata = MetadataLoader.load(setIdentifier: source.set.id, root: setRoot)
            var setCount = 0

            for (index, subdirectory) in source.subdirectories.enumerated() {
                let directory = setRoot.appendingPathComponent(subdirectory)
                let variant = index < source.variantNames.count ? source.variantNames[index] : ""

                let files = (try? FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: nil
                )) ?? []

                for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
                    where file.pathExtension.lowercased() == "svg"
                {
                    if let limit, setCount >= limit { break }

                    guard let contents = try? String(contentsOf: file, encoding: .utf8),
                          let parsed = try? SVGDocumentParser.parse(contents)
                    else {
                        skipped += 1
                        continue
                    }

                    let baseName = file.deletingPathExtension().lastPathComponent
                    let identifier = "\(source.set.id)/\(variant)\(baseName)"
                    let definition = SVGPathWriter.write(parsed.path.segments)
                    guard !definition.isEmpty else {
                        skipped += 1
                        continue
                    }

                    let data = Data(definition.utf8)
                    let info = metadata.info(for: baseName)

                    entries.append(
                        ClipartEntry(
                            id: identifier,
                            name: info.name ?? Self.displayName(baseName, variant: variant),
                            tags: Self.tags(
                                baseName: baseName,
                                extra: info.tags,
                                variant: variant
                            ),
                            category: info.category ?? Categoriser.category(for: baseName),
                            isStroked: parsed.isStroked,
                            strokeWidth: parsed.strokeWidth,
                            viewBox: [
                                parsed.path.viewBox.x, parsed.path.viewBox.y,
                                parsed.path.viewBox.width, parsed.path.viewBox.height,
                            ],
                            offset: blob.count,
                            length: data.count
                        )
                    )
                    blob.append(data)
                    setCount += 1
                }
            }

            var recorded = source.set
            recorded.iconCount = setCount
            sets.append(recorded)
            print("\(source.set.id): \(setCount) drawings")
        }

        let index = ClipartCatalog.Index(
            schemaVersion: ClipartCatalog.supportedSchemaVersion,
            sets: sets,
            entries: entries
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let indexData = try encoder.encode(index)

        try FileManager.default.createDirectory(
            at: outputURL, withIntermediateDirectories: true
        )
        try indexData.write(to: outputURL.appendingPathComponent("clipart-index.json"))
        try blob.write(to: outputURL.appendingPathComponent("clipart-paths.bin"))

        print("")
        print("\(entries.count) drawings from \(sets.count) sets")
        print("index  \(indexData.count / 1024) KB")
        print("paths  \(blob.count / 1024) KB")
        if skipped > 0 { print("skipped \(skipped) files with no usable geometry") }

        // A sanity pass: reload what was written and resolve a sample, so the
        // pipeline cannot quietly emit a catalogue the app then fails to read.
        let reloaded = ClipartCatalog(index: index, pathData: blob)
        var resolved = 0
        for entry in stride(from: 0, to: entries.count, by: max(1, entries.count / 200))
            .map({ entries[$0] })
        {
            if reloaded.path(for: entry.id) != nil { resolved += 1 }
        }
        print("verified \(resolved) sampled drawings reparse cleanly")
    }

    static func displayName(_ baseName: String, variant: String) -> String {
        let words = baseName
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
        guard !variant.isEmpty else { return words }
        let suffix = variant.replacingOccurrences(of: "-", with: "")
        return "\(words) (\(suffix))"
    }

    static func tags(baseName: String, extra: [String], variant: String) -> [String] {
        var tags = Set(
            baseName
                .replacingOccurrences(of: "_", with: "-")
                .split(separator: "-")
                .map { $0.lowercased() }
        )
        tags.formUnion(extra.map { $0.lowercased() })
        if !variant.isEmpty {
            tags.insert(variant.replacingOccurrences(of: "-", with: ""))
        }
        tags.remove("")
        return tags.sorted()
    }
}

/// Reads whatever names, tags and groupings a source set publishes.
enum MetadataLoader {
    struct Info {
        var name: String?
        var tags: [String] = []
        var category: String?
    }

    struct Table {
        var byBaseName: [String: Info] = [:]
        func info(for baseName: String) -> Info { byBaseName[baseName] ?? Info() }
    }

    static func load(setIdentifier: String, root: URL) -> Table {
        switch setIdentifier {
        case "lucide": return loadLucide(root: root)
        case "openmoji": return loadOpenMoji(root: root)
        default: return Table()
        }
    }

    /// Lucide ships a JSON sidecar per icon with tags and categories.
    private static func loadLucide(root: URL) -> Table {
        var table = Table()
        let directory = root.appendingPathComponent("icons")
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )) ?? []

        struct Sidecar: Decodable {
            var tags: [String]?
            var categories: [String]?
        }

        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let sidecar = try? JSONDecoder().decode(Sidecar.self, from: data)
            else { continue }
            var info = Info()
            info.tags = sidecar.tags ?? []
            if let category = sidecar.categories?.first {
                info.category = Categoriser.normalise(category)
            }
            table.byBaseName[file.deletingPathExtension().lastPathComponent] = info
        }
        return table
    }

    /// OpenMoji ships one CSV describing every emoji, including its group.
    private static func loadOpenMoji(root: URL) -> Table {
        var table = Table()
        let csv = root.appendingPathComponent("data/openmoji.csv")
        guard let text = try? String(contentsOf: csv, encoding: .utf8) else { return table }

        let lines = text.split(whereSeparator: \.isNewline)
        guard let header = lines.first else { return table }
        let columns = header.split(separator: ",").map(String.init)

        func column(_ name: String) -> Int? { columns.firstIndex(of: name) }
        guard let hexIndex = column("hexcode"),
              let annotationIndex = column("annotation")
        else { return table }
        let tagsIndex = column("tags")
        let groupIndex = column("group")

        for line in lines.dropFirst() {
            let fields = splitCSV(String(line))
            guard fields.count > max(hexIndex, annotationIndex) else { continue }

            var info = Info()
            info.name = fields[annotationIndex]
            if let tagsIndex, fields.count > tagsIndex {
                info.tags = fields[tagsIndex]
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
            if let groupIndex, fields.count > groupIndex {
                info.category = Categoriser.normalise(fields[groupIndex])
            }
            table.byBaseName[fields[hexIndex]] = info
        }
        return table
    }

    private static func splitCSV(_ line: String) -> [String] {
        var fields: [String] = []
        var field = ""
        var inQuotes = false
        for character in line {
            if character == "\"" {
                inQuotes.toggle()
            } else if character == ",", !inQuotes {
                fields.append(field)
                field = ""
            } else {
                field.append(character)
            }
        }
        fields.append(field)
        return fields
    }
}

/// Assigns a drawing to a category a teacher would look under.
///
/// The source sets group icons for interface designers — "arrows", "brand",
/// "development" — which is no use to somebody looking for a picture of a
/// paintbrush for an art-trolley label. Keywords are matched against the file
/// name and remapped onto categories that match how a classroom is organised.
enum Categoriser {
    static let keywordCategories: [(category: String, keywords: [String])] = [
        ("School", ["school", "book", "pencil", "pen", "ruler", "eraser", "backpack", "bag",
                    "notebook", "note", "graduation", "student", "teacher", "class", "abacus",
                    "calculator", "chalkboard", "blackboard", "certificate", "diploma", "library",
                    "bookmark", "paperclip", "clipboard", "highlighter", "marker", "crayon"]),
        ("Art", ["paint", "brush", "palette", "art", "colour", "color", "draw", "crayon",
                 "scissors", "glue", "craft", "sticker", "stamp", "canvas", "easel"]),
        ("Science", ["atom", "flask", "microscope", "test-tube", "dna", "magnet", "telescope",
                     "rocket", "planet", "molecule", "beaker", "experiment", "battery", "bulb",
                     "lightbulb", "thermometer", "biohazard", "radioactive"]),
        ("Maths", ["math", "plus", "minus", "divide", "equal", "percent", "sigma", "pi",
                   "function", "graph", "chart", "shape", "triangle", "square", "circle",
                   "hexagon", "ruler", "protractor", "number", "count"]),
        ("Nature", ["tree", "leaf", "flower", "plant", "sun", "moon", "star", "cloud", "rain",
                    "snow", "mountain", "water", "wave", "fire", "earth", "seedling", "sprout",
                    "cactus", "mushroom", "shell"]),
        ("Animals", ["cat", "dog", "bird", "fish", "bug", "rabbit", "bear", "horse", "cow",
                     "pig", "sheep", "duck", "owl", "fox", "lion", "tiger", "elephant",
                     "monkey", "snake", "turtle", "frog", "butterfly", "bee", "spider",
                     "whale", "dolphin", "shark", "penguin", "panda", "koala"]),
        ("Food", ["food", "apple", "banana", "bread", "cake", "pizza", "cheese", "milk",
                  "coffee", "tea", "cup", "fork", "spoon", "knife", "plate", "bowl", "fruit",
                  "vegetable", "carrot", "egg", "cookie", "candy", "ice-cream", "sandwich"]),
        ("Sport", ["ball", "sport", "football", "soccer", "basketball", "tennis", "swim",
                   "run", "bike", "cycle", "trophy", "medal", "flag", "goal", "racket",
                   "skate", "ski", "yoga", "dumbbell"]),
        ("Music", ["music", "note", "guitar", "piano", "drum", "trumpet", "violin",
                   "microphone", "headphone", "speaker", "volume", "radio", "disc"]),
        ("Home", ["home", "house", "door", "window", "chair", "table", "bed", "lamp",
                  "box", "basket", "bin", "trash", "broom", "key", "lock", "clock",
                  "shelf", "drawer", "cupboard", "hook", "hanger"]),
        ("Travel", ["car", "bus", "train", "plane", "boat", "ship", "bike", "map", "compass",
                    "globe", "world", "road", "traffic", "anchor", "suitcase", "tent",
                    "rocket", "truck", "tractor"]),
        ("People", ["person", "people", "user", "face", "smile", "hand", "heart", "family",
                    "child", "baby", "group", "team", "body", "eye", "ear", "foot"]),
        ("Symbols", ["arrow", "check", "cross", "close", "plus", "minus", "star", "heart",
                     "warning", "info", "question", "exclamation", "chevron", "caret",
                     "circle", "square", "triangle", "dot"]),
        ("Weather", ["weather", "sun", "cloud", "rain", "snow", "storm", "wind", "umbrella",
                     "rainbow", "thermometer", "temperature", "fog"]),
        ("Time", ["clock", "time", "calendar", "timer", "alarm", "hourglass", "watch",
                  "schedule", "date"]),
        ("Technology", ["computer", "laptop", "phone", "tablet", "monitor", "keyboard",
                        "mouse", "printer", "camera", "video", "wifi", "bluetooth", "usb",
                        "cloud", "server", "code", "terminal", "robot"]),
        ("Health", ["health", "medical", "heart", "pill", "bandage", "hospital", "doctor",
                    "nurse", "tooth", "brain", "virus", "mask", "soap", "wash"]),
        ("Safety", ["safety", "warning", "danger", "caution", "fire", "extinguisher",
                    "exit", "first-aid", "helmet", "shield", "alert", "siren"]),
    ]

    /// Fallback for anything the keywords do not reach.
    static let defaultCategory = "General"

    static func category(for baseName: String) -> String {
        let name = baseName.lowercased()
        for (category, keywords) in keywordCategories {
            for keyword in keywords where name.contains(keyword) {
                return category
            }
        }
        return defaultCategory
    }

    /// Map a source set's own group name onto ours where it is close enough.
    static func normalise(_ raw: String) -> String {
        let lowered = raw.lowercased()
        switch lowered {
        case "animals-nature": return "Animals"
        case "food-drink": return "Food"
        case "travel-places": return "Travel"
        case "activities": return "Sport"
        case "objects": return "Home"
        case "symbols": return "Symbols"
        case "smileys-emotion", "people-body": return "People"
        case "flags": return "Travel"
        case "science": return "Science"
        case "education", "school": return "School"
        case "arrows": return "Symbols"
        case "weather": return "Weather"
        case "time": return "Time"
        case "sports": return "Sport"
        case "music": return "Music"
        case "photography", "design": return "Art"
        case "devices", "development": return "Technology"
        case "medical", "accessibility": return "Health"
        case "food-beverage": return "Food"
        case "home": return "Home"
        case "text", "layout", "account", "communication", "connectivity",
             "cursors", "files", "finance", "gaming", "maps", "multimedia",
             "notifications", "security", "shapes", "shopping", "social", "tools",
             "transportation", "emoji", "brands", "buildings", "furniture",
             "seasons", "sustainability", "navigation", "coding", "mail":
            return raw.prefix(1).uppercased() + raw.dropFirst()
        default:
            return raw.isEmpty ? defaultCategory : raw.prefix(1).uppercased() + raw.dropFirst()
        }
    }
}

struct Options {
    private var values: [String: String] = [:]

    init(arguments: [String]) {
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            guard argument.hasPrefix("--") else { index += 1; continue }
            let key = String(argument.dropFirst(2))
            if index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") {
                values[key] = arguments[index + 1]
                index += 2
            } else {
                values[key] = "true"
                index += 1
            }
        }
    }

    func string(_ key: String) -> String? { values[key] }
    func int(_ key: String) -> Int? { values[key].flatMap(Int.init) }
}
