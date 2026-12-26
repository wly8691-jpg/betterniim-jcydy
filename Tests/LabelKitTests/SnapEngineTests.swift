import Foundation
import Testing

@testable import LabelKit

@Suite("Alignment guides")
struct SnapEngineTests {
    private func document(_ frames: [LabelRect] = []) -> LabelDocument {
        var document = LabelDocument(
            name: "s", size: LabelSize(width: 50, height: 30), margins: .zero
        )
        for frame in frames {
            document.add(LabelElement(frame: frame, content: .shape(ShapeContent(kind: .rectangle))))
        }
        return document
    }

    @Test("The label offers its margins and its middle")
    func labelGuides() {
        let guides = SnapEngine.guides(for: document(), excluding: nil)
        let vertical = guides.filter { $0.axis == .vertical }.map(\.position).sorted()
        let horizontal = guides.filter { $0.axis == .horizontal }.map(\.position).sorted()
        #expect(vertical == [0, 25, 50])
        #expect(horizontal == [0, 15, 30])
        #expect(guides.contains { $0.source == .labelCentre })
    }

    @Test("Every other element offers its edges and its middle")
    func elementGuides() {
        let doc = document([LabelRect(x: 10, y: 4, width: 20, height: 8)])
        let guides = SnapEngine.guides(for: doc, excluding: nil)
        let edges = guides.filter { $0.source == .elementEdge }.map(\.position).sorted()
        let centres = guides.filter { $0.source == .elementCentre }.map(\.position).sorted()
        #expect(edges == [4, 10, 12, 30])
        #expect(centres == [8, 20])
    }

    @Test("The element being dragged does not line up with itself")
    func excludesItself() {
        var doc = document([LabelRect(x: 10, y: 4, width: 20, height: 8)])
        let id = doc.elements[0].id
        let guides = SnapEngine.guides(for: doc, excluding: id)
        #expect(!guides.contains { $0.source == .elementEdge })

        // And with a second element present, only that one contributes.
        doc.add(LabelElement(frame: LabelRect(x: 2, y: 2, width: 5, height: 5),
                             content: .shape(ShapeContent(kind: .rectangle))))
        let two = SnapEngine.guides(for: doc, excluding: id)
        #expect(two.filter { $0.source == .elementEdge }.map(\.position).sorted() == [2, 7, 2, 7].sorted())
    }

    @Test("A frame just off a line is pulled onto it")
    func snapsToNearby() {
        let guides = SnapEngine.guides(for: document(), excluding: nil)
        let snap = SnapEngine.snap(
            LabelRect(x: 0.3, y: 0.2, width: 10, height: 5), to: guides
        )
        #expect(snap.frame.x == 0)
        #expect(snap.frame.y == 0)
        #expect(snap.active.count == 2)
        #expect(snap.active.allSatisfy { $0.source == .margin })
    }

    @Test("A frame well away from any line is left alone")
    func leavesDistantFramesAlone() {
        let guides = SnapEngine.guides(for: document(), excluding: nil)
        let original = LabelRect(x: 7, y: 9, width: 10, height: 5)
        let snap = SnapEngine.snap(original, to: guides)
        #expect(snap.frame == original)
        #expect(snap.active.isEmpty)
    }

    @Test("Centres line up with centres, not just edges")
    func snapsCentreToCentre() {
        // A 10 mm box whose middle is a fraction off the label's middle.
        let guides = SnapEngine.guides(for: document(), excluding: nil)
        let snap = SnapEngine.snap(
            LabelRect(x: 20.3, y: 2, width: 10, height: 5), to: guides
        )
        #expect(snap.frame.midX == 25)
        #expect(snap.active.contains { $0.source == .labelCentre && $0.axis == .vertical })
    }

    @Test("An element lines up with its neighbour")
    func snapsToAnotherElement() {
        let doc = document([LabelRect(x: 12, y: 4, width: 20, height: 8)])
        let guides = SnapEngine.guides(for: doc, excluding: nil)

        // Dragged to within a third of a millimetre of the neighbour's left edge.
        let snap = SnapEngine.snap(
            LabelRect(x: 11.7, y: 20, width: 6, height: 4), to: guides
        )
        #expect(snap.frame.x == 12)
        #expect(snap.active.contains { $0.source == .elementEdge && $0.axis == .vertical })
    }

    @Test("Only one line pulls per axis")
    func oneSnapPerAxis() {
        // Two guides within tolerance of the same edge: the nearer one wins and
        // the element does not judder between them.
        let guides = [
            AlignmentGuide(axis: .vertical, position: 10, source: .elementEdge),
            AlignmentGuide(axis: .vertical, position: 10.4, source: .elementEdge),
        ]
        let snap = SnapEngine.snap(
            LabelRect(x: 10.35, y: 0, width: 5, height: 5), to: guides
        )
        #expect(snap.active.count == 1)
        #expect(snap.frame.x == 10.4)
    }

    @Test("Snapping is idempotent")
    func idempotent() {
        // Dragging through a guide and stopping must not creep.
        let guides = SnapEngine.guides(for: document(), excluding: nil)
        let once = SnapEngine.snap(LabelRect(x: 0.4, y: 14.8, width: 10, height: 5), to: guides)
        let twice = SnapEngine.snap(once.frame, to: guides)
        #expect(once.frame == twice.frame)
    }

    @Test("Nothing snaps when there is nothing to snap to")
    func noGuides() {
        let original = LabelRect(x: 3, y: 3, width: 4, height: 4)
        let snap = SnapEngine.snap(original, to: [])
        #expect(snap.frame == original)
        #expect(snap.active.isEmpty)
    }
}
