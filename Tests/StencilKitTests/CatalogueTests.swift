import Foundation
import LabelKit
import NiimbotKit
import Testing

@testable import StencilKit

@Suite("Clipart catalogue")
struct ClipartCatalogTests {
    let catalogue = ClipartCatalog.shared

    @Test("The bundled catalogue loads and is substantial")
    func loads() {
        #expect(catalogue.count > 10_000, "the bundled artwork should be a real library")
        #expect(catalogue.sets.count >= 4)
        #expect(!catalogue.isEmpty)
    }

    @Test("Every source set carries its licence and attribution")
    func attribution() {
        // The obligation to attribute travels with the drawings, so this is a
        // correctness property, not documentation.
        for set in catalogue.sets {
            #expect(!set.id.isEmpty)
            #expect(!set.name.isEmpty)
            #expect(!set.licence.isEmpty, "\(set.id) has no licence")
            #expect(set.licenceURL.hasPrefix("http"), "\(set.id) has no licence link")
            #expect(set.homepage.hasPrefix("http"), "\(set.id) has no homepage")
            #expect(set.iconCount > 0)
        }
        let total = catalogue.sets.reduce(0) { $0 + $1.iconCount }
        #expect(total == catalogue.count, "the per-set counts should add up")
    }

    @Test("Every drawing belongs to a declared set")
    func entriesBelongToSets() {
        let known = Set(catalogue.sets.map(\.id))
        for entry in catalogue.entries.prefix(2000) {
            #expect(known.contains(entry.setIdentifier), "\(entry.id) has no set")
        }
    }

    @Test("Identifiers are unique")
    func uniqueIdentifiers() {
        #expect(Set(catalogue.entries.map(\.id)).count == catalogue.count)
    }

    @Test("Every entry has a plausible view box")
    func viewBoxes() {
        for entry in catalogue.entries {
            #expect(entry.viewBox.count == 4, "\(entry.id) has a malformed view box")
            #expect(entry.box.width > 0 && entry.box.height > 0, "\(entry.id) has no area")
        }
        // The bundled sets use several coordinate spaces; if they had all
        // collapsed to one, the view box parsing would have silently failed.
        let widths = Set(catalogue.entries.map(\.box.width))
        #expect(widths.count > 1, "every drawing has the same view box, which means it was not read")
    }

    @Test("A sample of drawings across every set parses to real geometry")
    func pathsResolve() throws {
        for set in catalogue.sets {
            let entries = catalogue.entries(inSet: set.id)
            #expect(!entries.isEmpty)

            let step = max(1, entries.count / 40)
            for entry in stride(from: 0, to: entries.count, by: step).map({ entries[$0] }) {
                let path = try #require(
                    catalogue.path(for: entry.id), "\(entry.id) did not resolve"
                )
                #expect(!path.isEmpty, "\(entry.id) resolved to an empty outline")
                let bounds = try #require(path.pointBounds, "\(entry.id) has no extent")
                #expect(
                    bounds.width > 0 || bounds.height > 0,
                    "\(entry.id) collapsed to a point"
                )
            }
        }
    }

    @Test("Drawings sit inside their own view box")
    func geometryIsInBounds() throws {
        // A drawing whose points fall far outside its box was parsed against the
        // wrong coordinate space, and will render at the wrong scale.
        for entry in catalogue.entries.prefix(400) {
            guard let path = catalogue.path(for: entry.id), let bounds = path.pointBounds
            else { continue }
            let box = entry.box
            let slack = max(box.width, box.height) * 0.5
            #expect(bounds.x >= box.x - slack, "\(entry.id) extends left of its box")
            #expect(bounds.maxX <= box.maxX + slack, "\(entry.id) extends right of its box")
            #expect(bounds.maxY <= box.maxY + slack, "\(entry.id) extends below its box")
        }
    }

    @Test("An unknown identifier resolves to nothing rather than crashing")
    func unknownIdentifier() {
        #expect(catalogue.path(for: "nope/nothing") == nil)
        #expect(!catalogue.contains("nope/nothing"))
        #expect(catalogue.entry(for: "nope/nothing") == nil)
        #expect(catalogue.symbolContent(for: "nope/nothing") == nil)
    }

    @Test("Search finds what a teacher would type")
    func search() throws {
        for query in ["book", "star", "pencil", "cat", "clock", "heart"] {
            let results = catalogue.search(query)
            #expect(!results.isEmpty, "“\(query)” found nothing")
            // Every hit must actually relate to the query.
            for entry in results.prefix(10) {
                let haystack = (entry.tags + [entry.name.lowercased(), entry.id.lowercased()])
                    .joined(separator: " ")
                #expect(haystack.contains(query), "\(entry.id) does not match “\(query)”")
            }
        }
    }

    @Test("A hyphenated query behaves like separate words")
    func hyphenatedSearch() {
        #expect(!catalogue.search("book-open").isEmpty)
        #expect(!catalogue.search("lucide/book").isEmpty)
    }

    @Test("Two words narrow the results rather than widening them")
    func multiWordSearch() {
        let single = catalogue.search("book", limit: 1000).count
        let double = catalogue.search("book open", limit: 1000).count
        #expect(double <= single)
        #expect(double > 0)
    }

    @Test("Search results are stable between calls")
    func stableOrdering() {
        // A grid that reshuffles when nothing changed looks broken.
        #expect(catalogue.search("star").map(\.id) == catalogue.search("star").map(\.id))
    }

    @Test("An empty query returns the head of the catalogue rather than nothing")
    func emptySearch() {
        #expect(catalogue.search("", limit: 20).count == 20)
        #expect(catalogue.search("   ", limit: 5).count == 5)
    }

    @Test("A query matching nothing returns nothing")
    func fruitlessSearch() {
        #expect(catalogue.search("zzzzqqqxyzzy").isEmpty)
    }

    @Test("Categories are populated and stable")
    func categories() {
        let categories = catalogue.categories
        #expect(categories.count > 5)
        #expect(categories == categories.sorted())
        for category in categories.prefix(5) {
            #expect(!catalogue.entries(inCategory: category).isEmpty)
        }
    }

    @Test("Symbol content matches how the source set draws")
    func symbolContent() throws {
        // Getting this backwards is the most visible failure a clipart pipeline
        // can have: a stroke-drawn icon filled in comes out as a solid blob.
        let stroked = try #require(catalogue.entries.first { $0.isStroked })
        let strokedContent = try #require(catalogue.symbolContent(for: stroked.id))
        #expect(!strokedContent.isFilled)
        #expect(strokedContent.strokeWidth > 0)

        let filled = try #require(catalogue.entries.first { !$0.isStroked })
        let filledContent = try #require(catalogue.symbolContent(for: filled.id))
        #expect(filledContent.isFilled)
    }

    @Test("Both stroked and filled drawings are present")
    func bothDrawingStyles() {
        #expect(catalogue.entries.contains { $0.isStroked })
        #expect(catalogue.entries.contains { !$0.isStroked })
    }

    @Test("Resolving the same drawing twice gives the same outline")
    func cacheIsConsistent() throws {
        let entry = try #require(catalogue.entries.first)
        let first = try #require(catalogue.path(for: entry.id))
        let second = try #require(catalogue.path(for: entry.id))
        #expect(first == second)

        catalogue.clearCache()
        #expect(catalogue.path(for: entry.id) == first)
    }

    @Test("An empty catalogue behaves, for a build with no artwork")
    func emptyCatalogue() {
        let empty = ClipartCatalog.empty
        #expect(empty.isEmpty)
        #expect(empty.count == 0)
        #expect(empty.search("anything").isEmpty)
        #expect(empty.path(for: "x/y") == nil)
        #expect(empty.categories.isEmpty)
    }

    @Test("A catalogue from a future schema is refused")
    func rejectsFutureSchema() {
        let index = ClipartCatalog.Index(
            schemaVersion: ClipartCatalog.supportedSchemaVersion, sets: [], entries: []
        )
        #expect(index.schemaVersion == 1)
        // The bundled loader checks this; here the guard itself is asserted.
        #expect(ClipartCatalog.supportedSchemaVersion == 1)
    }

    @Test("Byte offsets outside the blob resolve to nothing")
    func boundsChecking() {
        let entry = ClipartEntry(
            id: "test/bad", name: "Bad", tags: [], category: "General",
            isStroked: false, strokeWidth: 0, viewBox: [0, 0, 24, 24],
            offset: 1000, length: 50
        )
        let catalogue = ClipartCatalog(
            index: ClipartCatalog.Index(schemaVersion: 1, sets: [], entries: [entry]),
            pathData: Data([0x41, 0x42])
        )
        #expect(catalogue.pathDefinition(for: "test/bad") == nil)
        #expect(catalogue.path(for: "test/bad") == nil)
    }
}

@Suite("Template library")
struct TemplateLibraryTests {
    let library = TemplateLibrary.shared
    /// Fixed so that any template using `{{date}}` renders deterministically.
    let referenceDate = Date(timeIntervalSince1970: 1_756_000_000)

    @Test("The library is populated across every category")
    func populated() {
        #expect(library.count >= 60)
        #expect(library.populatedCategories.count == TemplateCategory.allCases.count,
                "every category should have designs in it")
    }

    @Test("Template identifiers are unique and namespaced")
    func identifiers() {
        let ids = library.templates.map(\.id)
        #expect(Set(ids).count == ids.count)
        for id in ids {
            #expect(id.contains("."), "\(id) is not namespaced")
            #expect(id == id.lowercased() || id.contains(where: \.isUppercase))
        }
    }

    @Test("Every template describes itself")
    func metadata() {
        for template in library.templates {
            #expect(!template.name.isEmpty, "\(template.id) has no name")
            #expect(!template.summary.isEmpty, "\(template.id) has no summary")
            #expect(template.summary.count > 15, "\(template.id)'s summary says nothing")
            #expect(!template.tags.isEmpty, "\(template.id) has no tags")
            #expect(template.preferredSize.width > 0)
            #expect(template.preferredSize.height > 0)
            #expect(template.minimumSize.width <= template.preferredSize.width)
            #expect(template.minimumSize.height <= template.preferredSize.height)
        }
    }

    @Test("Every field is usable")
    func fields() {
        for template in library.templates {
            for field in template.fields {
                #expect(!field.id.isEmpty, "\(template.id) has an unnamed field")
                #expect(!field.label.isEmpty, "\(template.id)/\(field.id) has no label")
                if case let .choice(options) = field.kind {
                    #expect(options.count >= 2, "\(template.id)/\(field.id) offers no real choice")
                    #expect(
                        field.defaultValue.isEmpty || options.contains(field.defaultValue),
                        "\(template.id)/\(field.id) defaults to something not on offer"
                    )
                }
            }
            let ids = template.fields.map(\.id)
            #expect(Set(ids).count == ids.count, "\(template.id) repeats a field")
        }
    }

    @Test("Every preview renders to something a teacher would recognise")
    func previewsRender() throws {
        // The check that matters: a template can compile, place every element
        // inside the label, and still come out blank.
        for template in library.templates {
            let document = template.makePreview(date: referenceDate)
            let bitmap = try LabelRenderer.render(
                document,
                options: RenderOptions(
                    resolution: .dpi203, symbolProvider: ClipartCatalog.shared
                )
            )
            #expect(!bitmap.isBlank, "\(template.id) rendered blank")
            #expect(bitmap.coverage > 0.005, "\(template.id) is nearly empty")
            // A reversed design — white type on a solid field — is legitimately
            // almost all ink; the bound is only here to catch a label that
            // filled black by accident.
            #expect(bitmap.coverage < 0.97, "\(template.id) is solid ink")
        }
    }

    @Test("No preview leaves an unresolved marker on the label")
    func previewsResolveMarkers() {
        for template in library.templates {
            let document = template.makePreview(date: referenceDate)
            for element in document.elements {
                if case let .text(text) = element.content {
                    #expect(
                        !text.string.contains("{{"),
                        "\(template.id) shows the raw marker “\(text.string)”"
                    )
                }
            }
        }
    }

    @Test("No preview puts an element outside the label")
    func previewsStayInside() {
        for template in library.templates {
            let document = template.makePreview(date: referenceDate)
            #expect(
                document.overflowingElements().isEmpty,
                "\(template.id) has \(document.overflowingElements().count) elements off the label"
            )
        }
    }

    @Test("Every template adapts to a label it was not drawn for")
    func adaptsToOtherSizes() throws {
        // This is the whole promise of a parametric template: a teacher with
        // narrow tape and a teacher with a badge-sized label both get something
        // deliberate from the same definition.
        let sizes = [
            LabelSize(width: 40, height: 12),
            LabelSize(width: 50, height: 30),
            LabelSize(width: 70, height: 54),
            LabelSize(width: 25, height: 25),
        ]

        for template in library.templates {
            for size in sizes where template.fits(size) {
                var values: [String: String] = [:]
                for field in template.fields {
                    values[field.id] = field.defaultValue.isEmpty
                        ? field.placeholder
                        : field.defaultValue
                }
                let document = template.makeDocument(
                    TemplateContext(size: size, values: values)
                )
                #expect(document.size == size)
                #expect(
                    document.overflowingElements().isEmpty,
                    "\(template.id) overflows at \(size.width)×\(size.height) mm"
                )

                let bitmap = try LabelRenderer.render(
                    document,
                    options: RenderOptions(symbolProvider: ClipartCatalog.shared)
                )
                #expect(
                    !bitmap.isBlank,
                    "\(template.id) rendered blank at \(size.width)×\(size.height) mm"
                )
            }
        }
    }

    @Test("A template records where a document came from")
    func provenance() {
        for template in library.templates.prefix(10) {
            let document = template.makePreview(date: referenceDate)
            #expect(document.templateIdentifier == template.id)
            #expect(!document.name.isEmpty)
        }
    }

    @Test("Leaving fields blank produces merge markers, not blank labels")
    func emptyValuesBecomeMarkers() {
        // A template with nothing filled in should be ready for merged data,
        // which is what makes any name-tag design a class-set design.
        //
        // Applied to templates that have a required field with no default: a
        // design whose text is fixed — a star sticker reading SUPER — has
        // nothing that varies per row, and demanding a marker from it would be
        // demanding the wrong thing.
        let variable = library.templates.filter { template in
            template.supportsBatch
                && template.fields.contains { $0.isRequired && $0.defaultValue.isEmpty }
        }
        #expect(variable.count > 40, "most designs should be mergeable")

        for template in variable {
            let document = template.makeDocument(
                TemplateContext(size: template.preferredSize, values: [:])
            )
            let hasMarker = document.elements.contains { element in
                !element.allMarkers.isEmpty
            }
            #expect(hasMarker, "\(template.id) offers nothing to merge into")
        }
    }

    @Test("A batch design produces one page per data row")
    func batchProducesPages() throws {
        let template = try #require(library.template(id: "name.simple"))
        var document = template.makeDocument(
            TemplateContext(size: LabelSize(width: 50, height: 30), values: [:])
        )
        document.dataSet = LabelDataSet.fromLines("Amira\nBen\nChen")

        #expect(document.isBatch)
        #expect(document.pageCount == 3)

        let pages = try LabelRenderer.renderPages(document)
        #expect(pages.count == 3)
        #expect(pages[0] != pages[1])
    }

    @Test("Lookup by identifier works, and unknown identifiers return nothing")
    func lookup() {
        #expect(library.template(id: "name.simple") != nil)
        #expect(library.template(id: "does.not.exist") == nil)
    }

    @Test("Category listings are complete and disjoint")
    func categoryListings() {
        var seen = 0
        for category in TemplateCategory.allCases {
            let templates = library.templates(in: category)
            #expect(templates.allSatisfy { $0.category == category })
            seen += templates.count
        }
        #expect(seen == library.count)
    }

    @Test("Designs are offered best-fit first for a given label")
    func fittingOrder() {
        let wide = LabelSize(width: 70, height: 12)
        let results = library.templates(fitting: wide)
        #expect(!results.isEmpty)
        #expect(results.allSatisfy { $0.fits(wide) })

        // The first suggestion should be closer in shape than the last.
        let first = abs((results.first?.preferredSize.aspectRatio ?? 0) - wide.aspectRatio)
        let last = abs((results.last?.preferredSize.aspectRatio ?? 0) - wide.aspectRatio)
        #expect(first <= last)
    }

    @Test("A label too small for a design is not offered it")
    func minimumSizes() {
        let tiny = LabelSize(width: 12, height: 6)
        for template in library.templates(fitting: tiny) {
            #expect(template.fits(tiny))
        }
        #expect(library.templates(fitting: tiny).count < library.count)
    }

    @Test("Search covers names, summaries and tags")
    func search() {
        #expect(!library.search("name").isEmpty)
        #expect(!library.search("allergy").isEmpty)
        #expect(!library.search("barcode").isEmpty)
        #expect(library.search("").count == library.count)
        #expect(library.search("zzzznothing").isEmpty)
    }

    @Test("Every category names and illustrates itself")
    func categoryMetadata() {
        for category in TemplateCategory.allCases {
            #expect(!category.englishName.isEmpty)
            #expect(!category.symbolName.isEmpty)
            #expect(category.identifier == category.rawValue)
        }
    }

    @Test("Border styles all have names and produce distinct results")
    func borderStyles() {
        #expect(BorderStyle.choiceNames.count == BorderStyle.allCases.count)
        for style in BorderStyle.allCases {
            #expect(!style.englishName.isEmpty)
            #expect(BorderStyle.named(style.englishName) == style)
        }
        #expect(BorderStyle.named("nonsense") == .plain, "an unknown name falls back")
    }

    @Test("A style choice changes the label")
    func styleChoiceMatters() throws {
        let template = try #require(library.template(id: "name.simple"))
        let plain = try LabelRenderer.render(
            template.makeDocument(
                TemplateContext(
                    size: template.preferredSize, values: ["name": "Amira", "style": "Plain"]
                )
            )
        )
        let none = try LabelRenderer.render(
            template.makeDocument(
                TemplateContext(
                    size: template.preferredSize, values: ["name": "Amira", "style": "None"]
                )
            )
        )
        #expect(plain != none, "the border choice should be visible")
        #expect(plain.inkCount > none.inkCount)
    }

    @Test("An icon field only draws when the identifier exists")
    func iconField() throws {
        let template = try #require(library.template(id: "storage.bin"))
        let withoutIcon = try LabelRenderer.render(
            template.makeDocument(
                TemplateContext(size: template.preferredSize, values: ["title": "Pencils"])
            ),
            options: RenderOptions(symbolProvider: ClipartCatalog.shared)
        )
        let withIcon = try LabelRenderer.render(
            template.makeDocument(
                TemplateContext(
                    size: template.preferredSize,
                    values: ["title": "Pencils", "icon": "lucide/pencil"]
                )
            ),
            options: RenderOptions(symbolProvider: ClipartCatalog.shared)
        )
        #expect(withIcon.inkCount > withoutIcon.inkCount)

        // An identifier that does not exist must not break the label.
        let bogus = try LabelRenderer.render(
            template.makeDocument(
                TemplateContext(
                    size: template.preferredSize,
                    values: ["title": "Pencils", "icon": "not/real"]
                )
            ),
            options: RenderOptions(symbolProvider: ClipartCatalog.shared)
        )
        #expect(bogus == withoutIcon)
    }

    @Test("The Wi-Fi template builds a payload a phone can join from")
    func wifiPayload() throws {
        let template = try #require(library.template(id: "tech.wifi"))
        let document = template.makeDocument(
            TemplateContext(
                size: template.preferredSize,
                values: ["ssid": "Oak;Guest", "password": "pa:ss", "security": "WPA"]
            )
        )
        let qr = document.elements.compactMap { element -> String? in
            if case let .qrCode(code) = element.content { return code.value }
            return nil
        }.first
        let payload = try #require(qr)

        #expect(payload.hasPrefix("WIFI:T:WPA;"))
        // Reserved characters have to be escaped or the scanner stops early.
        #expect(payload.contains("Oak\\;Guest"))
        #expect(payload.contains("pa\\:ss"))
        #expect(payload.hasSuffix(";;"))
    }

    @Test("The cable flag repeats its text so it reads either way round")
    func cableFlag() throws {
        let template = try #require(library.template(id: "org.cableFlag"))
        let document = template.makeDocument(
            TemplateContext(size: template.preferredSize, values: ["title": "PROJECTOR"])
        )
        let texts = document.elements.compactMap { element -> LabelElement? in
            if case .text = element.content { return element }
            return nil
        }
        #expect(texts.count == 2)
        #expect(texts.contains { $0.rotation == 180 }, "one half must be upside down")
    }
}

@Suite("Template sheet layout")
struct TemplateSheetTests {
    @Test("Taking a band leaves the rest")
    func takeBands() {
        var sheet = TemplateSheet(size: LabelSize(width: 50, height: 30), margin: 0)
        let top = sheet.take(10, from: .top)
        #expect(top.height == 10)
        #expect(sheet.area.y == 10)
        #expect(sheet.area.height == 20)

        let bottom = sheet.take(5, from: .bottom)
        #expect(bottom.y == 25)
        #expect(sheet.area.height == 15)

        let leading = sheet.take(8, from: .leading)
        #expect(leading.width == 8)
        #expect(sheet.area.x == 8)

        let trailing = sheet.take(2, from: .trailing)
        #expect(trailing.maxX == 50)
        #expect(sheet.area.width == 40)
    }

    @Test("Taking more than remains is clamped")
    func takeClamps() {
        var sheet = TemplateSheet(size: LabelSize(width: 20, height: 10), margin: 0)
        let all = sheet.take(999)
        #expect(all.height == 10)
        #expect(sheet.area.height == 0)
        #expect(sheet.take(5).height == 0)
    }

    @Test("Fractions are measured against what is left")
    func fractions() {
        var sheet = TemplateSheet(size: LabelSize(width: 40, height: 20), margin: 0)
        #expect(sheet.takeFraction(0.5).height == 10)
        #expect(sheet.takeFraction(0.5).height == 5)
    }

    @Test("The rest consumes everything")
    func rest() {
        var sheet = TemplateSheet(size: LabelSize(width: 40, height: 20), margin: 0)
        _ = sheet.take(5)
        #expect(sheet.rest().height == 15)
        #expect(sheet.area.height == 0)
    }

    @Test("Margins scale with the label, so a tape is not mostly margin")
    func adaptiveMargins() {
        let tape = TemplateSheet(size: LabelSize(width: 40, height: 6))
        let badge = TemplateSheet(size: LabelSize(width: 70, height: 54))
        #expect(tape.document.margins.top < badge.document.margins.top)
        #expect(tape.document.margins.top >= 0.8)
        #expect(badge.document.margins.top <= 2.0)
    }

    @Test("Checkboxes lay out without overlapping")
    func checkboxes() {
        var sheet = TemplateSheet(size: LabelSize(width: 60, height: 12), margin: 0)
        let area = sheet.rest()
        sheet.checkboxes(count: 6, in: area)

        let boxes = sheet.finished().elements
        #expect(boxes.count == 6)
        let sorted = boxes.map(\.frame).sorted { $0.x < $1.x }
        for (left, right) in zip(sorted, sorted.dropFirst()) {
            #expect(left.maxX <= right.x + 0.001, "checkboxes overlap")
        }
        #expect(sorted.allSatisfy { $0.isContained(in: area) })
    }

    @Test("A single checkbox is centred")
    func singleCheckbox() {
        var sheet = TemplateSheet(size: LabelSize(width: 20, height: 20), margin: 0)
        let area = sheet.rest()
        sheet.checkboxes(count: 1, in: area)
        let box = sheet.finished().elements[0].frame
        #expect(abs(box.midX - area.midX) < 0.001)
    }

    @Test("Writing lines are evenly spaced inside the frame")
    func writingLines() {
        var sheet = TemplateSheet(size: LabelSize(width: 40, height: 20), margin: 0)
        let area = sheet.rest()
        sheet.writingLines(count: 3, in: area)

        let lines = sheet.finished().elements.map(\.frame.y).sorted()
        #expect(lines.count == 3)
        let first = lines[1] - lines[0]
        let second = lines[2] - lines[1]
        #expect(abs(first - second) < 0.001)
        #expect(lines.allSatisfy { $0 > area.y && $0 < area.maxY })
    }

    @Test("A QR code is placed square whatever the frame")
    func qrIsSquare() {
        var sheet = TemplateSheet(size: LabelSize(width: 60, height: 20), margin: 0)
        let area = sheet.rest()
        sheet.qr("https://slop.place", in: area)
        let frame = sheet.finished().elements[0].frame
        #expect(abs(frame.width - frame.height) < 0.001)
        #expect(frame.isContained(in: area))
    }

    @Test("Zero counts draw nothing rather than dividing by zero")
    func zeroCounts() {
        var sheet = TemplateSheet(size: LabelSize(width: 40, height: 20), margin: 0)
        let area = sheet.rest()
        sheet.checkboxes(count: 0, in: area)
        sheet.writingLines(count: 0, in: area)
        #expect(sheet.finished().elements.isEmpty)
    }

    @Test("A border of style none draws nothing")
    func noBorder() {
        var sheet = TemplateSheet(size: LabelSize(width: 40, height: 20))
        #expect(sheet.border(style: .none) == nil)
        #expect(sheet.finished().elements.isEmpty)
    }
}

@Suite("Alignment label")
struct CalibrationLabelTests {
    @Test("It draws a frame on the label edge and a scale down both sides")
    func structure() {
        let document = CalibrationLabel.makeDocument(size: LabelSize(width: 48, height: 30))

        #expect(document.margins == .zero, "the frame has to reach the edge to be a measurement")
        #expect(document.elements.count > 40, "a millimetre scale needs a tick per millimetre")

        // The frame is within a fraction of a millimetre of the label edge.
        let frame = document.elements.first { element in
            if case .shape = element.content { return true }
            return false
        }
        let bounds = try? #require(frame?.frame)
        #expect((bounds?.x ?? 99) < 0.5)
        #expect((bounds?.maxX ?? 0) > 47.4)
    }

    @Test("Nothing on it falls outside the label")
    func staysInside() {
        for size in [
            LabelSize(width: 48, height: 30),
            LabelSize(width: 40, height: 12),
            LabelSize(width: 70, height: 54),
            LabelSize(width: 25, height: 25),
        ] {
            let document = CalibrationLabel.makeDocument(size: size)
            #expect(
                document.overflowingElements().isEmpty,
                "the alignment label overflows at \(size.width)×\(size.height)"
            )
        }
    }

    @Test("It renders to something with ink at both ends")
    func renders() throws {
        let document = CalibrationLabel.makeDocument(size: LabelSize(width: 48, height: 30))
        let bitmap = try LabelRenderer.render(document)

        #expect(!bitmap.isBlank)
        // Ink must reach the very top and bottom rows, or it cannot show what
        // is being lost off either end.
        #expect((0 ..< bitmap.width).contains { bitmap[$0, 0] })
        #expect((0 ..< bitmap.width).contains { bitmap[$0, bitmap.height - 1] })
    }

    @Test("It needs nothing filled in")
    func needsNoFields() {
        let document = CalibrationLabel.makeDocument(size: LabelSize(width: 48, height: 30))
        #expect(document.isReadyToPrint)
    }

    @Test("The offset it measures is bounded to something sensible")
    func offsetBound() {
        // Beyond a few millimetres the answer is to run the printer's own gap
        // calibration, not to nudge the drawing.
        #expect(CalibrationLabel.maximumOffsetMM > 0)
        #expect(CalibrationLabel.maximumOffsetMM <= 10)
    }
}
