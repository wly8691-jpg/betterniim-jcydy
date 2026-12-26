import CoreGraphics
import Foundation

/// A resolution-independent outline.
///
/// A plain value rather than a `CGPath`, which matters twice over: the clipart
/// catalogue can be parsed and tested without a graphics context, and a path can
/// be `Codable` and `Sendable` so it crosses into the renderer without ceremony.
public struct VectorPath: Hashable, Sendable, Codable {
    public enum Segment: Hashable, Sendable, Codable {
        case move(to: LabelPoint)
        case line(to: LabelPoint)
        case quadratic(control: LabelPoint, to: LabelPoint)
        case cubic(control1: LabelPoint, control2: LabelPoint, to: LabelPoint)
        case close
    }

    public enum FillRule: String, Hashable, Sendable, Codable {
        case nonZero
        case evenOdd
    }

    public var segments: [Segment]
    /// The coordinate space `segments` are expressed in.
    public var viewBox: LabelRect
    public var fillRule: FillRule

    public init(
        segments: [Segment] = [],
        viewBox: LabelRect = LabelRect(x: 0, y: 0, width: 1, height: 1),
        fillRule: FillRule = .nonZero
    ) {
        self.segments = segments
        self.viewBox = viewBox
        self.fillRule = fillRule
    }

    public var isEmpty: Bool { segments.isEmpty }

    /// Number of distinct subpaths.
    public var subpathCount: Int {
        segments.reduce(0) { count, segment in
            if case .move = segment { return count + 1 }
            return count
        }
    }

    /// The tightest box containing every point, ignoring curve overshoot.
    ///
    /// Control points are included, so the result can be slightly larger than the
    /// true outline. That is the safe direction: artwork is never clipped.
    public var pointBounds: LabelRect? {
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity

        func include(_ point: LabelPoint) {
            minX = Swift.min(minX, point.x); maxX = Swift.max(maxX, point.x)
            minY = Swift.min(minY, point.y); maxY = Swift.max(maxY, point.y)
        }

        for segment in segments {
            switch segment {
            case let .move(point), let .line(point):
                include(point)
            case let .quadratic(control, point):
                include(control); include(point)
            case let .cubic(control1, control2, point):
                include(control1); include(control2); include(point)
            case .close:
                break
            }
        }
        guard minX <= maxX else { return nil }
        return LabelRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Build a `CGPath` scaled into `rect`.
    ///
    /// - Parameter preservingAspectRatio: keep the artwork's proportions and
    ///   centre it, rather than stretching it to fill.
    public func cgPath(fitting rect: CGRect, preservingAspectRatio: Bool = true) -> CGPath {
        let path = CGMutablePath()
        guard !segments.isEmpty, viewBox.width > 0, viewBox.height > 0 else { return path }

        let scaleX = rect.width / viewBox.width
        let scaleY = rect.height / viewBox.height
        let scale = preservingAspectRatio ? min(scaleX, scaleY) : 1
        let effectiveX = preservingAspectRatio ? scale : scaleX
        let effectiveY = preservingAspectRatio ? scale : scaleY

        let drawnWidth = viewBox.width * effectiveX
        let drawnHeight = viewBox.height * effectiveY
        let offsetX = rect.minX + (rect.width - drawnWidth) / 2
        let offsetY = rect.minY + (rect.height - drawnHeight) / 2

        func map(_ point: LabelPoint) -> CGPoint {
            CGPoint(
                x: offsetX + (point.x - viewBox.x) * effectiveX,
                y: offsetY + (point.y - viewBox.y) * effectiveY
            )
        }

        for segment in segments {
            switch segment {
            case let .move(point):
                path.move(to: map(point))
            case let .line(point):
                path.addLine(to: map(point))
            case let .quadratic(control, point):
                path.addQuadCurve(to: map(point), control: map(control))
            case let .cubic(control1, control2, point):
                path.addCurve(to: map(point), control1: map(control1), control2: map(control2))
            case .close:
                path.closeSubpath()
            }
        }
        return path
    }

    /// Translate and scale every point into a new coordinate space.
    public func normalised(to box: LabelRect) -> VectorPath {
        guard let bounds = pointBounds, bounds.width > 0, bounds.height > 0 else { return self }
        let scaleX = box.width / bounds.width
        let scaleY = box.height / bounds.height

        func map(_ point: LabelPoint) -> LabelPoint {
            LabelPoint(
                x: box.x + (point.x - bounds.x) * scaleX,
                y: box.y + (point.y - bounds.y) * scaleY
            )
        }

        return VectorPath(
            segments: segments.map { segment in
                switch segment {
                case let .move(point): .move(to: map(point))
                case let .line(point): .line(to: map(point))
                case let .quadratic(control, point): .quadratic(control: map(control), to: map(point))
                case let .cubic(c1, c2, point): .cubic(control1: map(c1), control2: map(c2), to: map(point))
                case .close: .close
                }
            },
            viewBox: box,
            fillRule: fillRule
        )
    }
}

/// Supplies clipart to the renderer.
///
/// Implemented by `StencilKit`, which owns the catalogue. Keeping it a protocol
/// here is what stops the rendering layer from depending on the asset layer, so
/// a label can be rendered in a test with three shapes and no 15,000-icon
/// bundle to load.
public protocol SymbolProviding: Sendable {
    /// The outline for a catalogue identifier, or `nil` if unknown.
    func path(for identifier: String) -> VectorPath?
    /// Whether an identifier resolves, without building the path.
    func contains(_ identifier: String) -> Bool
}

/// A provider that knows nothing, used when no catalogue is supplied.
public struct EmptySymbolProvider: SymbolProviding {
    public init() {}
    public func path(for identifier: String) -> VectorPath? { nil }
    public func contains(_ identifier: String) -> Bool { false }
}
