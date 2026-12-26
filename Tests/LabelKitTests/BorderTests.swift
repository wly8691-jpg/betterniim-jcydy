import CoreGraphics
import Foundation
import NiimbotKit
import Testing

@testable import LabelKit

@Suite("Borders")
struct BorderTests {
    private func render(
        _ kind: BorderKind,
        size: LabelSize = LabelSize(width: 45, height: 22),
        lineWidth: Double = 0.4,
        inset: Double = 1,
        motifSize: Double = 3
    ) throws -> MonochromeBitmap {
        var document = LabelDocument(name: "b", size: size, margins: .zero)
        document.add(
            LabelElement(
                frame: LabelRect(x: 0, y: 0, width: size.width, height: size.height),
                content: .border(
                    BorderContent(
                        kind: kind, lineWidth: lineWidth,
                        inset: inset, motifSize: motifSize
                    )
                )
            )
        )
        return try LabelRenderer.render(document, options: RenderOptions(resolution: .dpi203))
    }

    @Test("Every border draws something", arguments: BorderKind.allCases)
    func drawsSomething(kind: BorderKind) throws {
        let bitmap = try render(kind)
        #expect(!bitmap.isBlank, "\(kind.rawValue) drew nothing")
        // A border that fills the label is not a border.
        #expect(bitmap.coverage < 0.55, "\(kind.rawValue) covers \(bitmap.coverage)")
    }

    @Test("Every border reaches all four sides", arguments: BorderKind.allCases)
    func reachesEverySide(kind: BorderKind) throws {
        // The failure this catches: geometry that only walks one edge, which
        // looks fine in a unit test that just checks for ink.
        let bitmap = try render(kind)
        let band = max(2, bitmap.height / 6)

        func hasInk(_ rows: Range<Int>, _ columns: Range<Int>) -> Bool {
            rows.contains { row in columns.contains { bitmap[$0, row] } }
        }
        #expect(hasInk(0 ..< band, 0 ..< bitmap.width), "\(kind.rawValue): nothing at the top")
        #expect(
            hasInk((bitmap.height - band) ..< bitmap.height, 0 ..< bitmap.width),
            "\(kind.rawValue): nothing at the bottom"
        )
        #expect(hasInk(0 ..< bitmap.height, 0 ..< band), "\(kind.rawValue): nothing on the left")
        #expect(
            hasInk(0 ..< bitmap.height, (bitmap.width - band) ..< bitmap.width),
            "\(kind.rawValue): nothing on the right"
        )
    }

    @Test("A border leaves the middle of the label alone", arguments: BorderKind.allCases)
    func leavesTheMiddleClear(kind: BorderKind) throws {
        // Except the paper styles, whose whole job is to rule the inside.
        guard kind.family != .paper else { return }
        let bitmap = try render(kind)
        let insetX = bitmap.width / 4
        let insetY = bitmap.height / 4
        let middleInk = (insetY ..< (bitmap.height - insetY)).reduce(0) { total, row in
            total + (insetX ..< (bitmap.width - insetX)).count { bitmap[$0, row] }
        }
        #expect(middleInk == 0, "\(kind.rawValue) drew \(middleInk) dots in the middle")
    }

    @Test("Rendering a border is deterministic", arguments: BorderKind.allCases)
    func deterministic(kind: BorderKind) throws {
        // Including the hand-drawn one, whose wobble is a hash rather than a
        // random number precisely so this holds.
        #expect(try render(kind) == render(kind))
    }

    @Test("A motif is the same size on a big label as on a small one")
    func motifsDoNotStretch() throws {
        // The reason these are geometry and not artwork. A drawing scaled into
        // a long thin box distorts; this must not.
        for kind in BorderKind.allCases where kind.family == .motifs {
            let small = try render(kind, size: LabelSize(width: 30, height: 20))
            let large = try render(kind, size: LabelSize(width: 70, height: 20))
            // Ink per millimetre of perimeter should be roughly constant.
            func density(_ bitmap: MonochromeBitmap, perimeter: Double) -> Double {
                Double(bitmap.inkCount) / perimeter
            }
            let a = density(small, perimeter: 2 * (30 + 20))
            let b = density(large, perimeter: 2 * (70 + 20))
            #expect(
                abs(a - b) / max(a, b) < 0.35,
                "\(kind.rawValue): \(a) dots/mm small vs \(b) large"
            )
        }
    }

    @Test("Every border has a family and only the repeating ones take a motif size")
    func families() {
        for kind in BorderKind.allCases {
            #expect(kind.hasMotif == (kind.family != .rules && kind.family != .corners))
        }
        // Every family is populated, or the picker shows an empty section.
        for family in BorderKind.Family.allCases {
            #expect(BorderKind.allCases.contains { $0.family == family }, "\(family) is empty")
        }
    }

    @Test("There are enough of them to be a library")
    func thereAreMany() {
        #expect(BorderKind.allCases.count >= 60)
        #expect(Set(BorderKind.allCases.map(\.rawValue)).count == BorderKind.allCases.count)
    }

    @Test("A border survives a degenerate frame rather than crashing")
    func degenerate() throws {
        for size in [LabelSize(width: 4, height: 4), LabelSize(width: 60, height: 3)] {
            for kind in BorderKind.allCases {
                _ = try render(kind, size: size, inset: 0)
            }
        }
    }

    @Test("A border round-trips through the document format")
    func roundTrips() throws {
        var document = LabelDocument(name: "b", size: LabelSize(width: 40, height: 20))
        for kind in BorderKind.allCases {
            document.add(
                LabelElement(
                    frame: LabelRect(x: 0, y: 0, width: 40, height: 20),
                    content: .border(BorderContent(kind: kind, lineWidth: 0.6, motifSize: 4))
                )
            )
        }
        let decoded = try LabelDocument.decoded(from: document.encoded())
        #expect(decoded == document)
    }
}
