import Foundation

/// A line an element can line up with while it is being dragged.
public struct AlignmentGuide: Hashable, Sendable {
    public enum Axis: Hashable, Sendable {
        /// A vertical line: constrains x.
        case vertical
        /// A horizontal line: constrains y.
        case horizontal
    }

    /// What the line comes from, which decides how prominently it is drawn.
    public enum Source: Hashable, Sendable {
        /// The label's own margin.
        case margin
        /// The middle of the label.
        case labelCentre
        /// The edge of another element.
        case elementEdge
        /// The middle of another element.
        case elementCentre
    }

    public var axis: Axis
    /// Where the line sits, in millimetres from the label's top-left.
    public var position: Double
    public var source: Source

    public init(axis: Axis, position: Double, source: Source) {
        self.axis = axis
        self.position = position
        self.source = source
    }
}

/// Lines up a dragged element with the label and with everything else on it.
///
/// Separate from the canvas so the arithmetic can be tested without a view, and
/// so the same rules apply to dragging, to resizing, and to the arrow keys.
public enum SnapEngine {
    /// How close a line has to be, in millimetres, before it pulls.
    ///
    /// Half a millimetre is four dots at 203 dpi: close enough that the user
    /// meant it, far enough that it is reachable with a finger on a canvas
    /// showing a 12 mm tape.
    public static let tolerance = 0.6

    /// Every line the element being moved could line up with.
    public static func guides(
        for document: LabelDocument,
        excluding excluded: UUID?
    ) -> [AlignmentGuide] {
        var guides: [AlignmentGuide] = []
        let bounds = document.contentBounds

        guides.append(.init(axis: .vertical, position: bounds.x, source: .margin))
        guides.append(.init(axis: .vertical, position: bounds.maxX, source: .margin))
        guides.append(.init(axis: .vertical, position: bounds.midX, source: .labelCentre))
        guides.append(.init(axis: .horizontal, position: bounds.y, source: .margin))
        guides.append(.init(axis: .horizontal, position: bounds.maxY, source: .margin))
        guides.append(.init(axis: .horizontal, position: bounds.midY, source: .labelCentre))

        for element in document.visibleElements where element.id != excluded {
            let frame = element.frame
            guides.append(.init(axis: .vertical, position: frame.x, source: .elementEdge))
            guides.append(.init(axis: .vertical, position: frame.maxX, source: .elementEdge))
            guides.append(.init(axis: .vertical, position: frame.midX, source: .elementCentre))
            guides.append(.init(axis: .horizontal, position: frame.y, source: .elementEdge))
            guides.append(.init(axis: .horizontal, position: frame.maxY, source: .elementEdge))
            guides.append(.init(axis: .horizontal, position: frame.midY, source: .elementCentre))
        }
        return guides
    }

    /// The result of snapping: where the frame ended up, and what it caught on.
    public struct Snap: Equatable, Sendable {
        public var frame: LabelRect
        /// The lines that actually pulled, for the canvas to draw.
        public var active: [AlignmentGuide]

        public init(frame: LabelRect, active: [AlignmentGuide] = []) {
            self.frame = frame
            self.active = active
        }
    }

    /// Pull a frame onto the nearest line on each axis, if one is close enough.
    ///
    /// Each of the frame's three interesting positions per axis — leading edge,
    /// centre, trailing edge — is tested against every guide, and the closest
    /// match under ``tolerance`` wins. Only one snap happens per axis: applying
    /// two would fight each other and the element would judder.
    public static func snap(
        _ frame: LabelRect,
        to guides: [AlignmentGuide],
        tolerance: Double = tolerance
    ) -> Snap {
        var result = frame
        var active: [AlignmentGuide] = []

        for axis in [AlignmentGuide.Axis.vertical, .horizontal] {
            let candidates = guides.filter { $0.axis == axis }
            guard !candidates.isEmpty else { continue }

            let leading = axis == .vertical ? result.x : result.y
            let extent = axis == .vertical ? result.width : result.height
            let positions = [leading, leading + extent / 2, leading + extent]

            var best: (guide: AlignmentGuide, delta: Double)?
            for guide in candidates {
                for position in positions {
                    let delta = guide.position - position
                    if abs(delta) <= tolerance,
                       abs(delta) < abs(best?.delta ?? .greatestFiniteMagnitude) {
                        best = (guide, delta)
                    }
                }
            }

            guard let best else { continue }
            if axis == .vertical {
                result.origin.x += best.delta
            } else {
                result.origin.y += best.delta
            }
            active.append(best.guide)
        }

        return Snap(frame: result, active: active)
    }
}
