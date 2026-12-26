import Foundation
import NiimbotKit
import Testing

@testable import LabelKit

@Suite("Geometry")
struct GeometryTests {
    @Test("Rectangles report their edges and centre")
    func rectangleEdges() {
        let rect = LabelRect(x: 10, y: 20, width: 30, height: 40)
        #expect(rect.maxX == 40)
        #expect(rect.maxY == 60)
        #expect(rect.midX == 25)
        #expect(rect.midY == 40)
        #expect(rect.center == LabelPoint(x: 25, y: 40))
    }

    @Test("Insetting shrinks from every edge and never goes negative")
    func inset() {
        let rect = LabelRect(x: 0, y: 0, width: 10, height: 10)
        #expect(rect.inset(by: 2) == LabelRect(x: 2, y: 2, width: 6, height: 6))
        #expect(rect.inset(by: 20).width == 0)
        #expect(
            rect.inset(top: 1, left: 2, bottom: 3, right: 4)
                == LabelRect(x: 2, y: 1, width: 4, height: 6)
        )
    }

    @Test("Containment and intersection behave as expected")
    func containment() {
        let outer = LabelRect(x: 0, y: 0, width: 50, height: 30)
        let inner = LabelRect(x: 5, y: 5, width: 10, height: 10)
        let overhanging = LabelRect(x: 45, y: 5, width: 10, height: 10)

        #expect(inner.isContained(in: outer))
        #expect(!overhanging.isContained(in: outer))
        #expect(outer.contains(LabelPoint(x: 25, y: 15)))
        #expect(!outer.contains(LabelPoint(x: 60, y: 15)))
        #expect(outer.intersects(overhanging))
        #expect(!inner.intersects(LabelRect(x: 30, y: 20, width: 5, height: 5)))
    }

    @Test("Containment tolerates the rounding a millimetre-to-dot conversion adds")
    func containmentTolerance() {
        let bounds = LabelRect(x: 0, y: 0, width: 50, height: 30)
        let flush = LabelRect(x: 0, y: 0, width: 50.005, height: 30)
        #expect(flush.isContained(in: bounds), "a hundredth of a millimetre is not an overflow")
    }

    @Test("Union covers both rectangles")
    func union() {
        let a = LabelRect(x: 0, y: 0, width: 10, height: 10)
        let b = LabelRect(x: 20, y: 5, width: 10, height: 10)
        #expect(a.union(b) == LabelRect(x: 0, y: 0, width: 30, height: 15))
    }

    @Test("Millimetres convert to dots at the printer's resolution")
    func resolution() {
        #expect(Resolution.dpi203.wholeDots(25.4) == 203)
        #expect(Resolution.dpi300.wholeDots(25.4) == 300)
        #expect(abs(Resolution.dpi203.millimetres(203) - 25.4) < 0.001)
        #expect(abs(Resolution.dpi203.dotsPerMM - 7.992) < 0.01)
        // A nonsensical resolution is clamped rather than dividing by zero.
        #expect(Resolution(dpi: 0).dpi == 1)
    }

    @Test("Sizes transpose and report their aspect")
    func sizes() {
        let size = LabelSize(width: 50, height: 30)
        #expect(size.transposed == LabelSize(width: 30, height: 50))
        #expect(size.area == 1500)
        #expect(abs(size.aspectRatio - 50.0 / 30.0) < 0.0001)
        #expect(LabelSize.zero.aspectRatio == 0)
    }

    @Test("Orientation says whether the axes swap and cycles through all four")
    func orientation() {
        #expect(!LabelOrientation.portrait.swapsAxes)
        #expect(LabelOrientation.landscape.swapsAxes)
        #expect(LabelOrientation.landscapeReversed.swapsAxes)
        #expect(LabelOrientation.portrait.degrees == 0)
        #expect(LabelOrientation.landscape.degrees == 90)

        var current = LabelOrientation.portrait
        for _ in 0 ..< 4 { current = current.next }
        #expect(current == .portrait)
    }
}

@Suite("Placeholders")
struct PlaceholderTests {
    @Test("A field is replaced from the row")
    func substitutes() {
        #expect(
            PlaceholderResolver.resolve("Hello {{name}}", with: ["name": "Amira"])
                == "Hello Amira"
        )
    }

    @Test("Several fields in one string are all replaced")
    func multipleFields() {
        let result = PlaceholderResolver.resolve(
            "{{first}} {{last}} — {{class}}",
            with: ["first": "Sam", "last": "Okafor", "class": "4B"]
        )
        #expect(result == "Sam Okafor — 4B")
    }

    @Test("A missing field falls back, or stays visible so the typo is obvious")
    func fallbacks() {
        #expect(PlaceholderResolver.resolve("{{name|Guest}}", with: [:]) == "Guest")
        // No fallback: leave it standing rather than printing a blank label.
        #expect(PlaceholderResolver.resolve("{{naem}}", with: ["name": "x"]) == "{{naem}}")
        // An empty value counts as missing.
        #expect(PlaceholderResolver.resolve("{{name|Guest}}", with: ["name": ""]) == "Guest")
    }

    @Test("The row number is available as a built-in")
    func rowNumber() {
        #expect(
            PlaceholderResolver.resolve("No. {{#}}", with: [:], rowNumber: 7) == "No. 7"
        )
    }

    @Test("Data wins over a built-in of the same name")
    func dataBeatsBuiltIn() {
        // A spreadsheet with its own "date" column is more likely what the
        // teacher meant than today's date.
        let result = PlaceholderResolver.resolve(
            "{{date}}", with: ["date": "Term 3"], date: Date()
        )
        #expect(result == "Term 3")
    }

    @Test("Date and time resolve to something non-empty")
    func dateAndTime() {
        let stamp = PlaceholderResolver.resolve(
            "{{date}} {{time}}", with: [:], date: Date(timeIntervalSince1970: 0),
            locale: Locale(identifier: "en_GB")
        )
        #expect(!stamp.contains("{{"))
        #expect(stamp.count > 3)
    }

    @Test("Text with no placeholders is returned untouched")
    func passesThrough() {
        #expect(PlaceholderResolver.resolve("Plain text", with: ["a": "b"]) == "Plain text")
        #expect(!PlaceholderResolver.containsPlaceholders("Plain text"))
        #expect(PlaceholderResolver.containsPlaceholders("{{a}}"))
    }

    @Test("Malformed markers do not derail the scanner")
    func malformed() {
        #expect(PlaceholderResolver.resolve("{{unclosed", with: [:]) == "{{unclosed")
        #expect(PlaceholderResolver.resolve("closed}}", with: [:]) == "closed}}")
        #expect(PlaceholderResolver.resolve("{{}}", with: [:]) == "{{}}")
        // A nested opener means the earlier one was literal text.
        let nested = PlaceholderResolver.resolve("{{ {{name}}", with: ["name": "x"])
        #expect(nested.hasSuffix("x"))
    }

    @Test("The field names a template needs are discoverable")
    func discovery() {
        let found = PlaceholderResolver.placeholders(in: "{{first}} {{last}} {{#}} {{first}}")
        #expect(found == ["first", "last"], "built-ins are excluded and duplicates collapse")
    }

    @Test("Whitespace inside a marker is ignored")
    func trimsWhitespace() {
        #expect(PlaceholderResolver.resolve("{{ name }}", with: ["name": "Ada"]) == "Ada")
    }
}

@Suite("Data sets")
struct DataSetTests {
    @Test("A pasted list becomes one row per line")
    func fromLines() {
        let data = LabelDataSet.fromLines("Amira\nBen\n\n  Chen  \n")
        #expect(data.count == 3)
        #expect(data.columns == ["name"])
        #expect(data[0]?["name"] == "Amira")
        #expect(data[2]?["name"] == "Chen", "surrounding whitespace is trimmed")
    }

    @Test("CSV takes its header from the first line")
    func fromCSV() {
        let data = LabelDataSet.fromDelimitedText("name,class\nAmira,4B\nBen,4C\n")
        #expect(data.columns == ["name", "class"])
        #expect(data.count == 2)
        #expect(data[1]?["class"] == "4C")
    }

    @Test("Quoted CSV fields may contain the delimiter")
    func quotedFields() {
        let data = LabelDataSet.fromDelimitedText("name,note\n\"Okafor, Sam\",\"said \"\"hi\"\"\"\n")
        #expect(data[0]?["name"] == "Okafor, Sam")
        #expect(data[0]?["note"] == "said \"hi\"")
    }

    @Test("Blank lines are skipped and unnamed columns get a placeholder name")
    func tolerance() {
        let data = LabelDataSet.fromDelimitedText("name,,other\nA,B,C\n\n")
        #expect(data.columns == ["name", "column2", "other"])
        #expect(data.count == 1)
        #expect(LabelDataSet.fromDelimitedText("").isEmpty)
    }

    @Test("Tab-separated text works with the same parser")
    func tabSeparated() {
        let data = LabelDataSet.fromDelimitedText("name\tclass\nAmira\t4B\n", delimiter: "\t")
        #expect(data.columns == ["name", "class"])
        #expect(data[0]?["class"] == "4B")
    }

    @Test("Out-of-range access returns nothing rather than trapping")
    func bounds() {
        let data = LabelDataSet.fromLines("A")
        #expect(data[0] != nil)
        #expect(data[5] == nil)
        #expect(data[-1] == nil)
    }
}

@Suite("Label documents")
struct LabelDocumentTests {
    private func sampleDocument() -> LabelDocument {
        var document = LabelDocument(
            name: "Name tag",
            size: LabelSize(width: 50, height: 30),
            labelType: .withGaps
        )
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 46, height: 14),
                content: .text(TextContent(string: "{{name}}", fontSize: 14))
            )
        )
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 18, width: 46, height: 10),
                content: .barcode(BarcodeContent(value: "{{id}}", symbology: .code128))
            )
        )
        return document
    }

    @Test("A document round-trips through its own encoder")
    func codableRoundTrip() throws {
        var document = sampleDocument()
        document.dataSet = LabelDataSet.fromLines("Amira\nBen")
        document.assets = ["logo": Data([0x01, 0x02, 0x03])]
        document.tags = ["classroom", "name tags"]

        let decoded = try LabelDocument.decoded(from: try document.encoded())
        #expect(decoded == document)
    }

    @Test("Encoding the same document twice gives identical bytes")
    func stableEncoding() throws {
        // Byte stability is what lets sync avoid pointless conflicts.
        let document = sampleDocument()
        #expect(try document.encoded() == document.encoded())
    }

    @Test("A document from a newer format is refused with an explanation")
    func rejectsNewerFormat() throws {
        var document = sampleDocument()
        document.formatVersion = LabelDocument.currentFormatVersion + 1
        let data = try LabelDocument.makeEncoder().encode(document)

        #expect(throws: LabelDocument.DocumentError.self) {
            try LabelDocument.decoded(from: data)
        }
        #expect(
            !LabelDocument.DocumentError
                .formatTooNew(found: 2, supported: 1).description.isEmpty
        )
    }

    @Test("Orientation swaps the rendered size but not the stored size")
    func orientation() {
        var document = sampleDocument()
        #expect(document.renderedSize == LabelSize(width: 50, height: 30))

        document.orientation = .landscape
        #expect(document.size == LabelSize(width: 50, height: 30), "the label itself is unchanged")
        #expect(document.renderedSize == LabelSize(width: 30, height: 50))
        #expect(document.bounds.width == 30)
    }

    @Test("Margins define the content area")
    func margins() {
        var document = sampleDocument()
        document.margins = LabelInsets(top: 1, leading: 2, bottom: 3, trailing: 4)
        let content = document.contentBounds
        #expect(content.x == 2)
        #expect(content.y == 1)
        #expect(content.width == 50 - 2 - 4)
        #expect(content.height == 30 - 1 - 3)
        #expect(LabelInsets(all: 2).top == 2)
    }

    @Test("The fields a design needs are collected from every element")
    func placeholders() {
        #expect(sampleDocument().placeholders == ["name", "id"])
    }

    @Test("A design with data and placeholders is a batch")
    func batchDetection() {
        var document = sampleDocument()
        #expect(!document.isBatch, "no data yet")
        #expect(document.pageCount == 1)

        document.dataSet = LabelDataSet.fromDelimitedText("name,id\nAmira,001\nBen,002\n")
        #expect(document.isBatch)
        #expect(document.pageCount == 2)

        // Data with nothing to substitute into is not a batch.
        var plain = LabelDocument(name: "Plain")
        plain.dataSet = LabelDataSet.fromLines("A\nB")
        #expect(!plain.isBatch)
    }

    @Test("Resolving a batch produces one document per row with values filled in")
    func resolvesPages() throws {
        var document = sampleDocument()
        document.dataSet = LabelDataSet.fromDelimitedText("name,id\nAmira,001\nBen,002\n")

        let pages = document.resolvedPages()
        #expect(pages.count == 2)

        guard case let .text(first) = pages[0].elements[0].content,
              case let .barcode(firstCode) = pages[0].elements[1].content,
              case let .text(second) = pages[1].elements[0].content
        else {
            Issue.record("element contents changed shape")
            return
        }
        #expect(first.string == "Amira")
        #expect(firstCode.value == "001")
        #expect(second.string == "Ben")
        #expect(pages[0].dataSet == nil, "a resolved page carries no data of its own")
    }

    @Test("A design with no data resolves to just itself")
    func resolvesWithoutData() {
        let document = sampleDocument()
        #expect(document.resolvedPages().count == 1)
    }

    @Test("Row numbers are one-based across a batch")
    func rowNumbers() {
        var document = LabelDocument(name: "Numbered")
        document.add(
            LabelElement(
                frame: LabelRect(x: 0, y: 0, width: 10, height: 10),
                content: .text(TextContent(string: "{{#}}"))
            )
        )
        document.dataSet = LabelDataSet.fromLines("A\nB\nC")

        let strings = document.resolvedPages().compactMap { page -> String? in
            guard case let .text(text) = page.elements[0].content else { return nil }
            return text.string
        }
        #expect(strings == ["1", "2", "3"])
    }

    @Test("Elements straying off the label are reported rather than clipped silently")
    func overflow() {
        var document = sampleDocument()
        #expect(document.overflowingElements().isEmpty)

        document.add(
            LabelElement(
                frame: LabelRect(x: 45, y: 2, width: 20, height: 10),
                content: .text(TextContent(string: "too wide"))
            )
        )
        #expect(document.overflowingElements().count == 1)
    }

    @Test("Hidden elements are excluded from rendering but not from the document")
    func hiddenElements() {
        var document = sampleDocument()
        var element = document.elements[0]
        element.isHidden = true
        document.update(element)

        #expect(document.elements.count == 2)
        #expect(document.visibleElements.count == 1)
        #expect(document.overflowingElements().count == 0)
    }

    @Test("Editing operations add, update, remove and reorder")
    func editing() {
        var document = sampleDocument()
        let firstID = document.elements[0].id
        let secondID = document.elements[1].id

        document.bringToFront(id: firstID)
        #expect(document.elements.last?.id == firstID)

        document.sendToBack(id: firstID)
        #expect(document.elements.first?.id == firstID)

        document.remove(id: secondID)
        #expect(document.elements.count == 1)
        #expect(document.element(id: secondID) == nil)
        #expect(document.element(id: firstID) != nil)

        // Reordering an element that is not there is a no-op, not a crash.
        document.bringToFront(id: UUID())
        document.sendToBack(id: UUID())
        document.remove(id: UUID())
        #expect(document.elements.count == 1)
    }

    @Test("Duplicating gives fresh identifiers throughout")
    func duplication() {
        let original = sampleDocument()
        let copy = original.duplicated(named: "Copy")

        #expect(copy.id != original.id)
        #expect(copy.name == "Copy")
        #expect(copy.elements.count == original.elements.count)
        #expect(Set(copy.elements.map(\.id)).isDisjoint(with: Set(original.elements.map(\.id))))
    }

    @Test("Copies are at least one")
    func copiesClamped() {
        #expect(LabelDocument(name: "x", copies: 0).copies == 1)
        #expect(LabelDocument(name: "x", copies: -3).copies == 1)
        #expect(LabelDocument(name: "x", copies: 5).copies == 5)
    }

    @Test("Every element kind reports a stable identifier")
    func contentKinds() {
        let contents: [ElementContent] = [
            .text(TextContent(string: "x")),
            .barcode(BarcodeContent(value: "1")),
            .qrCode(QRContent(value: "1")),
            .symbol(SymbolContent(identifier: "a/b")),
            .image(ImageContent(assetIdentifier: "a")),
            .shape(ShapeContent()),
            .line(LineContent()),
            .table(TableContent()),
        ]
        let identifiers = contents.map(\.kindIdentifier)
        #expect(Set(identifiers).count == contents.count)
        #expect(identifiers.allSatisfy { !$0.isEmpty })
    }

    @Test("An element resolves its own placeholders")
    func elementResolution() {
        let element = LabelElement(
            frame: .zero,
            content: .table(TableContent(cells: ["{{a}}", "plain"]))
        )
        #expect(element.placeholders == ["a"])

        guard case let .table(table) = element.resolving(["a": "filled"]).content else {
            Issue.record("content changed shape")
            return
        }
        #expect(table.cells == ["filled", "plain"])
        #expect(table.cell(row: 0, column: 0) == "filled")
        #expect(table.cell(row: 9, column: 9) == "", "out-of-range cells are blank")
    }

    @Test("Fill styles declare roughly how much ink they use")
    func fillCoverage() {
        #expect(FillStyle.none.coverage == 0)
        #expect(FillStyle.solid.coverage == 1)
        #expect(FillStyle.halftone25.coverage < FillStyle.halftone50.coverage)
        #expect(FillStyle.halftone50.coverage < FillStyle.halftone75.coverage)
    }
}

@Suite("Unfilled fields")
struct UnresolvedMarkerTests {
    private func markerDocument() -> LabelDocument {
        var document = LabelDocument(name: "Tag", size: LabelSize(width: 50, height: 30))
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 46, height: 26),
                content: .text(TextContent(string: "{{name}}"))
            )
        )
        return document
    }

    @Test("A design with a field and no data reports what is missing")
    func reportsMissingFields() {
        let document = markerDocument()
        #expect(document.unresolvedMarkers() == ["name"])
        #expect(!document.isReadyToPrint)
    }

    @Test("Merging data clears the report")
    func dataClearsIt() {
        var document = markerDocument()
        document.dataSet = LabelDataSet.fromLines("Amira\nBen")
        #expect(document.unresolvedMarkers().isEmpty)
        #expect(document.isReadyToPrint)
    }

    @Test("A row missing a column still reports that field")
    func partialData() {
        var document = markerDocument()
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 20, width: 46, height: 8),
                content: .text(TextContent(string: "{{class}}"))
            )
        )
        document.dataSet = LabelDataSet.fromLines("Amira\nBen")

        #expect(document.unresolvedMarkers() == ["class"], "the unmapped field is named")
        #expect(!document.isReadyToPrint)
    }

    @Test("Built-in markers do not count as missing")
    func builtInsResolve() {
        var document = LabelDocument(name: "Date", size: LabelSize(width: 40, height: 12))
        document.add(
            LabelElement(
                frame: LabelRect(x: 1, y: 1, width: 38, height: 10),
                content: .text(TextContent(string: "{{date}}"))
            )
        )
        #expect(document.unresolvedMarkers().isEmpty)
        #expect(document.isReadyToPrint)
    }

    @Test("A design with a fallback is ready even with no data")
    func fallbacksResolve() {
        var document = LabelDocument(name: "Tag", size: LabelSize(width: 40, height: 20))
        document.add(
            LabelElement(
                frame: LabelRect(x: 1, y: 1, width: 38, height: 18),
                content: .text(TextContent(string: "{{name|Guest}}"))
            )
        )
        #expect(document.unresolvedMarkers().isEmpty)
    }

    @Test("A plain design is always ready")
    func plainDesign() {
        var document = LabelDocument(name: "Plain", size: LabelSize(width: 40, height: 20))
        document.add(
            LabelElement(
                frame: LabelRect(x: 1, y: 1, width: 38, height: 18),
                content: .text(TextContent(string: "Reading corner"))
            )
        )
        #expect(document.isReadyToPrint)
    }

    @Test("A hidden element with a field does not block printing")
    func hiddenElementsIgnored() {
        var document = markerDocument()
        document.elements[0].isHidden = true
        #expect(document.isReadyToPrint, "what is not printed cannot print a marker")
    }
}

@Suite("Vertical alignment")
struct VerticalOffsetTests {
    private func barDocument() -> LabelDocument {
        var document = LabelDocument(name: "Bar", size: LabelSize(width: 40, height: 20))
        document.margins = .zero
        document.add(
            LabelElement(
                frame: LabelRect(x: 5, y: 9, width: 30, height: 2),
                content: .shape(ShapeContent(kind: .rectangle, fill: .solid, stroke: .none))
            )
        )
        return document
    }

    @Test("A positive offset moves the design down the label")
    func movesDown() throws {
        let document = barDocument()
        let centred = try LabelRenderer.render(document)
        let nudged = try LabelRenderer.render(
            document, options: RenderOptions(verticalOffsetMM: 2)
        )

        let before = try #require(centred.inkBounds)
        let after = try #require(nudged.inkBounds)
        // Two millimetres at 203 dpi is about sixteen dots.
        #expect(after.y > before.y)
        #expect(abs((after.y - before.y) - 16) <= 2, "moved \(after.y - before.y) dots")
    }

    @Test("A negative offset moves it up")
    func movesUp() throws {
        let document = barDocument()
        let centred = try #require(try LabelRenderer.render(document).inkBounds)
        let nudged = try #require(
            try LabelRenderer.render(
                document, options: RenderOptions(verticalOffsetMM: -2)
            ).inkBounds
        )
        #expect(nudged.y < centred.y)
    }

    @Test("No offset changes nothing")
    func zeroIsIdentity() throws {
        let document = barDocument()
        #expect(
            try LabelRenderer.render(document)
                == LabelRenderer.render(document, options: RenderOptions(verticalOffsetMM: 0))
        )
    }

    @Test("The page keeps its size whatever the offset")
    func sizeUnchanged() throws {
        let document = barDocument()
        let nudged = try LabelRenderer.render(
            document, options: RenderOptions(verticalOffsetMM: 3)
        )
        #expect(nudged.width == 320)
        #expect(nudged.height == 160)
    }
}
