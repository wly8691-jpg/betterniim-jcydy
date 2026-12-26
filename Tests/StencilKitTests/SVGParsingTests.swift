import Foundation
import LabelKit
import Testing

@testable import StencilKit

@Suite("SVG path parsing")
struct SVGPathParserTests {
    @Test("Absolute commands produce the points they name")
    func absoluteCommands() throws {
        let segments = try SVGPathParser.parse("M 10 20 L 30 40 Z")
        #expect(segments.count == 3)
        #expect(segments[0] == .move(to: LabelPoint(x: 10, y: 20)))
        #expect(segments[1] == .line(to: LabelPoint(x: 30, y: 40)))
        #expect(segments[2] == .close)
    }

    @Test("Relative commands accumulate from the current point")
    func relativeCommands() throws {
        let segments = try SVGPathParser.parse("m 10 10 l 5 0 l 0 5")
        #expect(segments[1] == .line(to: LabelPoint(x: 15, y: 10)))
        #expect(segments[2] == .line(to: LabelPoint(x: 15, y: 15)))
    }

    @Test("Horizontal and vertical commands keep the other coordinate")
    func horizontalVertical() throws {
        let segments = try SVGPathParser.parse("M 5 5 H 20 V 30 h -5 v -10")
        #expect(segments[1] == .line(to: LabelPoint(x: 20, y: 5)))
        #expect(segments[2] == .line(to: LabelPoint(x: 20, y: 30)))
        #expect(segments[3] == .line(to: LabelPoint(x: 15, y: 30)))
        #expect(segments[4] == .line(to: LabelPoint(x: 15, y: 20)))
    }

    @Test("A repeated command with no letter is implied")
    func implicitRepeats() throws {
        // "L 0 0 1 1 2 2" is three lines, not one. A parser that requires a
        // letter per command silently truncates most real icon sets.
        let segments = try SVGPathParser.parse("M 0 0 L 1 1 2 2 3 3")
        #expect(segments.count == 4)
        #expect(segments[3] == .line(to: LabelPoint(x: 3, y: 3)))
    }

    @Test("A repeat after a move is a line, not another move")
    func implicitLineAfterMove() throws {
        let segments = try SVGPathParser.parse("M 0 0 10 10 20 20")
        #expect(segments.count == 3)
        #expect(segments[0] == .move(to: LabelPoint(x: 0, y: 0)))
        #expect(segments[1] == .line(to: LabelPoint(x: 10, y: 10)))
        #expect(segments[2] == .line(to: LabelPoint(x: 20, y: 20)))
    }

    @Test("Cubic and quadratic curves keep their control points")
    func curves() throws {
        let segments = try SVGPathParser.parse("M 0 0 C 1 2 3 4 5 6 Q 7 8 9 10")
        #expect(
            segments[1] == .cubic(
                control1: LabelPoint(x: 1, y: 2),
                control2: LabelPoint(x: 3, y: 4),
                to: LabelPoint(x: 5, y: 6)
            )
        )
        #expect(
            segments[2] == .quadratic(control: LabelPoint(x: 7, y: 8), to: LabelPoint(x: 9, y: 10))
        )
    }

    @Test("Smooth curves mirror the previous control point")
    func smoothCurves() throws {
        // After a cubic ending at (5,6) with second control (3,4), an S command
        // implies a first control at (7,8) — the reflection through the end.
        let segments = try SVGPathParser.parse("M 0 0 C 1 2 3 4 5 6 S 10 10 12 12")
        guard case let .cubic(control1, _, _) = segments[2] else {
            Issue.record("expected a cubic")
            return
        }
        #expect(control1 == LabelPoint(x: 7, y: 8))
    }

    @Test("A smooth curve with nothing to mirror uses the current point")
    func smoothWithoutPredecessor() throws {
        let segments = try SVGPathParser.parse("M 5 5 S 10 10 12 12")
        guard case let .cubic(control1, _, _) = segments[1] else {
            Issue.record("expected a cubic")
            return
        }
        #expect(control1 == LabelPoint(x: 5, y: 5))
    }

    @Test("Smooth quadratics mirror too")
    func smoothQuadratic() throws {
        let segments = try SVGPathParser.parse("M 0 0 Q 2 2 4 0 T 8 0")
        guard case let .quadratic(control, point) = segments[2] else {
            Issue.record("expected a quadratic")
            return
        }
        #expect(control == LabelPoint(x: 6, y: -2))
        #expect(point == LabelPoint(x: 8, y: 0))
    }

    @Test("Arc flags are single characters, even when run into the next number")
    func packedArcFlags() throws {
        // The exact form from Lucide's book-open: `A2 2 0 0022 17` is flags 0
        // and 0 followed by the point (22, 17). Read as ordinary numbers, the
        // coordinate is swallowed and the arc collapses to nothing.
        let packed = try SVGPathParser.parse("M 20 19 A2 2 0 0022 17")
        let spaced = try SVGPathParser.parse("M 20 19 A 2 2 0 0 0 22 17")
        #expect(packed == spaced)
        #expect(packed.count > 1, "the arc must produce geometry")

        // And the arc must actually end where it was told to.
        guard case let .cubic(_, _, end) = packed.last else {
            Issue.record("expected the arc to end in a cubic")
            return
        }
        #expect(abs(end.x - 22) < 0.001)
        #expect(abs(end.y - 17) < 0.001)
    }

    @Test("Both arc flags are honoured", arguments: [(false, false), (false, true), (true, false), (true, true)])
    func arcFlags(large: Bool, sweep: Bool) throws {
        let definition = "M 0 0 A 10 10 0 \(large ? 1 : 0)\(sweep ? 1 : 0) 10 10"
        let segments = try SVGPathParser.parse(definition)
        #expect(segments.count >= 2)
        guard case let .cubic(_, _, end) = segments.last else {
            Issue.record("expected a cubic")
            return
        }
        #expect(abs(end.x - 10) < 0.001)
        #expect(abs(end.y - 10) < 0.001)
    }

    @Test("A large arc produces more segments than a small one")
    func arcSubdivision() throws {
        let small = try SVGPathParser.parse("M 0 0 A 10 10 0 0 1 10 10")
        let large = try SVGPathParser.parse("M 0 0 A 10 10 0 1 1 10 10")
        #expect(large.count > small.count, "a three-quarter turn needs more cubics")
    }

    @Test("An arc with a zero radius degrades to a straight line")
    func degenerateArc() throws {
        let segments = try SVGPathParser.parse("M 0 0 A 0 0 0 0 0 10 10")
        #expect(segments[1] == .line(to: LabelPoint(x: 10, y: 10)))
    }

    @Test("An arc whose endpoints coincide draws nothing")
    func emptyArc() throws {
        let segments = try SVGPathParser.parse("M 5 5 A 10 10 0 0 1 5 5")
        #expect(segments.count == 1, "only the move survives")
    }

    @Test("Radii too small for the endpoints are scaled up rather than failing")
    func scaledRadii() throws {
        // The specification says to enlarge the radii until the arc can reach.
        let segments = try SVGPathParser.parse("M 0 0 A 1 1 0 0 1 100 0")
        guard case let .cubic(_, _, end) = segments.last else {
            Issue.record("expected a cubic")
            return
        }
        #expect(abs(end.x - 100) < 0.001)
    }

    @Test("Numbers in every notation are read")
    func numberFormats() throws {
        let segments = try SVGPathParser.parse("M -1.5 +2 L .5 1e2 L 3.5e-1 -2.5E1")
        #expect(segments[0] == .move(to: LabelPoint(x: -1.5, y: 2)))
        #expect(segments[1] == .line(to: LabelPoint(x: 0.5, y: 100)))
        #expect(segments[2] == .line(to: LabelPoint(x: 0.35, y: -25)))
    }

    @Test("Commas and negatives serve as separators")
    func separators() throws {
        let commas = try SVGPathParser.parse("M0,0L10,10")
        let negatives = try SVGPathParser.parse("M0 0L-10-10")
        #expect(commas[1] == .line(to: LabelPoint(x: 10, y: 10)))
        #expect(negatives[1] == .line(to: LabelPoint(x: -10, y: -10)))
    }

    @Test("Closing returns the cursor to the start of the subpath")
    func closeReturnsToStart() throws {
        let segments = try SVGPathParser.parse("M 10 10 L 20 20 Z l 5 5")
        // The relative line after Z is measured from (10,10), not from (20,20).
        #expect(segments.last == .line(to: LabelPoint(x: 15, y: 15)))
    }

    @Test("An empty or meaningless definition is refused")
    func rejectsEmpty() {
        #expect(throws: SVGPathParser.ParseError.self) { try SVGPathParser.parse("") }
        #expect(throws: SVGPathParser.ParseError.self) { try SVGPathParser.parse("   ") }
    }

    @Test("A command missing its parameters is refused")
    func rejectsTruncated() {
        #expect(throws: SVGPathParser.ParseError.self) { try SVGPathParser.parse("M 10") }
        #expect(throws: SVGPathParser.ParseError.self) { try SVGPathParser.parse("M 0 0 C 1 2 3") }
        #expect(throws: SVGPathParser.ParseError.self) { try SVGPathParser.parse("M 0 0 A 5 5 0") }
    }

    @Test("An unknown command letter is refused")
    func rejectsUnknownCommand() {
        #expect(throws: SVGPathParser.ParseError.self) { try SVGPathParser.parse("M 0 0 X 5 5") }
    }
}

@Suite("SVG documents")
struct SVGDocumentTests {
    @Test("A stroke-only file is recognised as stroked")
    func strokedFile() throws {
        let source = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none"
             stroke="currentColor" stroke-width="2">
          <path d="M4 4 L20 20"/>
        </svg>
        """
        let result = try SVGDocumentParser.parse(source)
        #expect(result.isStroked)
        #expect(result.strokeWidth == 2)
        #expect(result.path.viewBox == LabelRect(x: 0, y: 0, width: 24, height: 24))
    }

    @Test("A fill-only file is recognised as filled")
    func filledFile() throws {
        let source = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">
          <path d="M2 2 L14 2 L14 14 Z" fill="currentColor"/>
        </svg>
        """
        let result = try SVGDocumentParser.parse(source)
        #expect(!result.isStroked)
        #expect(result.path.viewBox.width == 16)
    }

    @Test("The viewBox attribute is found whatever its case")
    func viewBoxCase() throws {
        // Attribute names are matched lower-cased; asking for "viewBox" misses
        // every file and silently falls back to a 24-unit box, which is right
        // for two of the bundled sets by coincidence and wrong for the rest.
        for spelling in ["viewBox", "viewbox", "VIEWBOX"] {
            let source = """
            <svg \(spelling)="0 0 72 72"><path d="M0 0 L1 1"/></svg>
            """
            let result = try SVGDocumentParser.parse(source)
            #expect(result.path.viewBox.width == 72, "\(spelling) was not read")
        }
    }

    @Test("A file with no viewBox falls back to a documented default")
    func missingViewBox() throws {
        let result = try SVGDocumentParser.parse(#"<svg><path d="M0 0 L1 1"/></svg>"#)
        #expect(result.path.viewBox == SVGDocumentParser.defaultViewBox)
    }

    @Test("A malformed viewBox is reported rather than guessed at")
    func invalidViewBox() {
        #expect(throws: SVGDocumentParser.ParseError.self) {
            try SVGDocumentParser.parse(#"<svg viewBox="nonsense"><path d="M0 0 L1 1"/></svg>"#)
        }
        #expect(throws: SVGDocumentParser.ParseError.self) {
            try SVGDocumentParser.parse(#"<svg viewBox="0 0 0 0"><path d="M0 0 L1 1"/></svg>"#)
        }
    }

    @Test("Primitives are flattened into the same outline", arguments: [
        #"<circle cx="12" cy="12" r="6"/>"#,
        #"<ellipse cx="12" cy="12" rx="6" ry="4"/>"#,
        #"<rect x="2" y="2" width="20" height="20"/>"#,
        #"<rect x="2" y="2" width="20" height="20" rx="4"/>"#,
        #"<line x1="0" y1="0" x2="24" y2="24"/>"#,
        #"<polyline points="0,0 12,12 24,0"/>"#,
        #"<polygon points="0,0 12,12 24,0"/>"#,
    ])
    func primitives(markup: String) throws {
        let source = #"<svg viewBox="0 0 24 24" stroke="black" fill="none">"# + markup + "</svg>"
        let result = try SVGDocumentParser.parse(source)
        #expect(!result.path.isEmpty, "\(markup) produced no geometry")
        let bounds = result.path.pointBounds
        #expect(bounds != nil)
        #expect((bounds?.width ?? 0) > 0 || (bounds?.height ?? 0) > 0)
    }

    @Test("A circle is drawn as a closed loop of four curves")
    func circleShape() throws {
        let source = #"<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="6"/></svg>"#
        let result = try SVGDocumentParser.parse(source)
        let bounds = try #require(result.path.pointBounds)
        // The control points sit slightly outside the true circle, so the box is
        // a little larger than 12 units — but not much.
        #expect(bounds.width >= 12 && bounds.width < 13.5)
        #expect(result.path.segments.last == .close)
    }

    @Test("A rounded rectangle clamps radii that exceed half its size")
    func roundedRectangleClamping() throws {
        let source = #"<svg viewBox="0 0 24 24"><rect x="0" y="0" width="10" height="10" rx="99"/></svg>"#
        let result = try SVGDocumentParser.parse(source)
        let bounds = try #require(result.path.pointBounds)
        #expect(bounds.width <= 10.001)
        #expect(bounds.height <= 10.001)
    }

    @Test("A file with no geometry at all is refused")
    func noGeometry() {
        #expect(throws: SVGDocumentParser.ParseError.self) {
            try SVGDocumentParser.parse(#"<svg viewBox="0 0 24 24"><title>Nothing</title></svg>"#)
        }
    }

    @Test("Several elements combine into one outline")
    func multipleElements() throws {
        let source = """
        <svg viewBox="0 0 24 24" fill="none" stroke="black" stroke-width="2">
          <circle cx="6" cy="6" r="3"/>
          <path d="M12 12 L20 20"/>
          <line x1="0" y1="24" x2="24" y2="24"/>
        </svg>
        """
        let result = try SVGDocumentParser.parse(source)
        #expect(result.path.subpathCount >= 3)
        #expect(result.isStroked)
    }

    @Test("Comments, declarations and closing tags are skipped")
    func skipsNonElements() throws {
        let source = """
        <?xml version="1.0"?>
        <!-- a comment -->
        <svg viewBox="0 0 24 24"><g id="line"><path d="M0 0 L1 1"/></g></svg>
        """
        let result = try SVGDocumentParser.parse(source)
        #expect(!result.path.isEmpty)
    }

    @Test("Attribute values may be single-quoted")
    func singleQuotes() throws {
        let source = "<svg viewBox='0 0 48 48'><path d='M0 0 L1 1'/></svg>"
        let result = try SVGDocumentParser.parse(source)
        #expect(result.path.viewBox.width == 48)
    }
}

@Suite("SVG path writing")
struct SVGPathWriterTests {
    @Test("Written paths parse back to the same geometry")
    func roundTrip() throws {
        let original = try SVGPathParser.parse(
            "M 10 20 L 30 40 C 1 2 3 4 5 6 Q 7 8 9 10 Z"
        )
        let written = SVGPathWriter.write(original)
        let reparsed = try SVGPathParser.parse(written)
        #expect(reparsed == original)
    }

    @Test("An arc survives the round trip as the cubics it became")
    func arcRoundTrip() throws {
        let original = try SVGPathParser.parse("M 0 0 A 10 10 0 1 1 10 10")
        let reparsed = try SVGPathParser.parse(SVGPathWriter.write(original, precision: 6))
        #expect(reparsed.count == original.count)
    }

    @Test("Whole numbers are written without a decimal point")
    func compactNumbers() {
        let written = SVGPathWriter.write([
            .move(to: LabelPoint(x: 10, y: 20)),
            .line(to: LabelPoint(x: 1.5, y: -2.25)),
        ])
        #expect(written.contains("M 10 20"))
        #expect(!written.contains("10.000"))
        #expect(written.contains("1.5"))
    }

    @Test("Precision is respected and trailing zeros trimmed")
    func precision() {
        let written = SVGPathWriter.write(
            [.move(to: LabelPoint(x: 1.23456789, y: 0))], precision: 3
        )
        #expect(written.contains("1.235"))
        #expect(!written.contains("1.2350"))
    }

    @Test("Negative numbers need no separator before them")
    func negativeNumbers() {
        let written = SVGPathWriter.write([.line(to: LabelPoint(x: -5, y: -6))])
        #expect(written == "L-5-6")
    }

    @Test("An empty path writes an empty string")
    func emptyPath() {
        #expect(SVGPathWriter.write([]).isEmpty)
    }
}
