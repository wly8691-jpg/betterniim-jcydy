import CoreGraphics
import Foundation

/// A border element.
public struct BorderContent: Codable, Hashable, Sendable {
    public var kind: BorderKind
    /// Rule weight in millimetres.
    public var lineWidth: Double
    /// Distance from the element's own frame to the border, in millimetres.
    public var inset: Double
    /// Size of the repeating motif in millimetres, where the style has one.
    public var motifSize: Double

    public init(
        kind: BorderKind = .line,
        lineWidth: Double = 0.5,
        inset: Double = 0,
        motifSize: Double = 3
    ) {
        self.kind = kind
        self.lineWidth = lineWidth
        self.inset = inset
        self.motifSize = motifSize
    }
}

/// Draws ``BorderContent``.
///
/// Deterministic throughout, including the hand-drawn style: the wobble is a
/// hash of the point's position, not a random number, so the same label prints
/// the same way twice and the golden-image tests mean something.
public enum BorderRenderer {
    public static func draw(_ border: BorderContent, in frame: CGRect, context: CGContext) {
        let width = max(0.05, CGFloat(border.lineWidth))
        let rect = frame.insetBy(
            dx: CGFloat(border.inset) + width / 2,
            dy: CGFloat(border.inset) + width / 2
        )
        guard rect.width > 0, rect.height > 0 else { return }

        context.saveGState()
        context.setStrokeColor(gray: 0, alpha: 1)
        context.setFillColor(gray: 0, alpha: 1)
        context.setLineWidth(width)
        context.setLineJoin(.round)
        context.setLineCap(.round)

        switch border.kind {
        case .line:
            context.stroke(rect)
        case .double:
            context.stroke(rect)
            context.setLineWidth(width * 0.5)
            context.stroke(rect.insetBy(dx: width * 2.5, dy: width * 2.5))
        case .triple:
            context.stroke(rect)
            context.setLineWidth(width * 0.6)
            context.stroke(rect.insetBy(dx: width * 2, dy: width * 2))
            context.stroke(rect.insetBy(dx: width * 4, dy: width * 4))
        case .thickThin:
            context.setLineWidth(width * 1.8)
            context.stroke(rect)
            context.setLineWidth(width * 0.4)
            context.stroke(rect.insetBy(dx: width * 2.6, dy: width * 2.6))
        case .thinThick:
            context.setLineWidth(width * 0.4)
            context.stroke(rect)
            context.setLineWidth(width * 1.8)
            context.stroke(rect.insetBy(dx: width * 2.6, dy: width * 2.6))
        case .hairlineInset:
            context.setLineWidth(width * 0.35)
            context.stroke(rect)
            context.stroke(rect.insetBy(dx: width * 1.4, dy: width * 1.4))
        case .rounded:
            let radius = min(rect.width, rect.height) * 0.12
            context.addPath(
                CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            )
            context.strokePath()
        case .dashed:
            context.setLineDash(phase: 0, lengths: [width * 4, width * 3])
            context.stroke(rect)
        case .dotted:
            context.setLineDash(phase: 0, lengths: [0.01, width * 2.6])
            context.stroke(rect)
        case .dashDot:
            context.setLineDash(phase: 0, lengths: [width * 5, width * 2, 0.01, width * 2])
            context.stroke(rect)
        case .sketchy:
            drawSketchy(in: rect, context: context)

        case .corners:
            drawCorners(in: rect, length: min(rect.width, rect.height) * 0.22, context: context)
        case .brackets:
            drawBrackets(in: rect, context: context)
        case .cut:
            drawCut(in: rect, cut: min(rect.width, rect.height) * 0.09, context: context)
        case .ticket:
            drawTicket(in: rect, radius: min(rect.width, rect.height) * 0.09, context: context)
        case .tab:
            drawTab(in: rect, context: context)

        case .vine, .ivy, .laurel, .rosevine, .curls, .swirls, .filigree,
             .lace, .garland, .petals, .ribbon:
            drawFlourish(border, in: rect, context: context)
        case .ornateCorners:
            drawOrnateCorners(border, in: rect, context: context)

        case .notebook, .grid, .graph, .dottedGrid:
            drawRuled(border, in: rect, context: context)
        case .filmstrip:
            drawFilmstrip(border, in: rect, context: context)
        case .stitch:
            context.setLineDash(phase: 0, lengths: [width * 2.5, width * 1.8])
            context.stroke(rect)
            context.setLineDash(phase: 0, lengths: [])
            context.setLineWidth(width * 0.5)
            context.stroke(rect.insetBy(dx: -width * 2, dy: -width * 2))

        default:
            if border.kind.motif != nil {
                drawMotifs(border, in: rect, context: context)
            } else {
                drawProfile(border, in: rect, context: context)
            }
        }

        context.restoreGState()
    }

    // MARK: - Rules

    /// A rule redrawn as if by hand.
    ///
    /// The wobble is derived from each point's own coordinates, so it is stable
    /// across runs and machines.
    private static func drawSketchy(in rect: CGRect, context: CGContext) {
        let path = CGMutablePath()
        for pass in 0 ..< 2 {
            for edge in Edge.allCases {
                let (from, to) = edge.endpoints(of: rect)
                let length = hypot(to.x - from.x, to.y - from.y)
                guard length > 0 else { continue }
                let along = CGPoint(x: (to.x - from.x) / length, y: (to.y - from.y) / length)
                let normal = CGPoint(x: -along.y, y: along.x)
                let steps = max(3, Int(length / 2))
                let amplitude = min(rect.width, rect.height) * 0.012

                for step in 0 ... steps {
                    let distance = length * CGFloat(step) / CGFloat(steps)
                    let base = point(from, along, distance)
                    let jitter = wobble(base, salt: pass) * amplitude
                    let p = offset(base, normal, jitter)
                    if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
            }
        }
        context.addPath(path)
        context.strokePath()
    }

    /// A deterministic value in -1...1 from a point.
    private static func wobble(_ p: CGPoint, salt: Int) -> CGFloat {
        var hash = UInt64(bitPattern: Int64(p.x * 977) &* 73_856_093)
        hash ^= UInt64(bitPattern: Int64(p.y * 977) &* 19_349_663)
        hash ^= UInt64(salt &* 83_492_791)
        hash = hash &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return CGFloat(Double(hash >> 11) / Double(UInt64(1) << 53)) * 2 - 1
    }

    // MARK: - Corners and cutouts

    private static func drawCorners(in rect: CGRect, length: CGFloat, context: CGContext) {
        let path = CGMutablePath()
        for (corner, dx, dy) in [
            (CGPoint(x: rect.minX, y: rect.minY), CGFloat(1), CGFloat(1)),
            (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.minX, y: rect.maxY), 1, -1),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
        ] {
            path.move(to: CGPoint(x: corner.x + dx * length, y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * length))
        }
        context.addPath(path)
        context.strokePath()
    }

    /// Corner brackets with a second, shorter rule inside them.
    private static func drawBrackets(in rect: CGRect, context: CGContext) {
        let length = min(rect.width, rect.height) * 0.26
        drawCorners(in: rect, length: length, context: context)
        drawCorners(
            in: rect.insetBy(dx: length * 0.22, dy: length * 0.22),
            length: length * 0.5,
            context: context
        )
    }

    private static func drawCut(in rect: CGRect, cut: CGFloat, context: CGContext) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + cut, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + cut))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cut))
        path.addLine(to: CGPoint(x: rect.maxX - cut, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + cut, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cut))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cut))
        path.closeSubpath()
        context.addPath(path)
        context.strokePath()
    }

    private static func drawTicket(in rect: CGRect, radius: CGFloat, context: CGContext) {
        context.stroke(rect)
        for centre in [
            CGPoint(x: rect.minX, y: rect.midY),
            CGPoint(x: rect.maxX, y: rect.midY),
        ] {
            let notch = CGRect(
                x: centre.x - radius, y: centre.y - radius,
                width: radius * 2, height: radius * 2
            )
            context.saveGState()
            context.setFillColor(gray: 1, alpha: 1)
            context.fillEllipse(in: notch)
            context.setStrokeColor(gray: 0, alpha: 1)
            context.strokeEllipse(in: notch)
            context.restoreGState()
        }
    }

    /// A file-folder tab across the top.
    private static func drawTab(in rect: CGRect, context: CGContext) {
        let tabHeight = min(rect.height * 0.18, rect.width * 0.09)
        let body = CGRect(
            x: rect.minX, y: rect.minY + tabHeight,
            width: rect.width, height: rect.height - tabHeight
        )
        let path = CGMutablePath()
        path.addRect(body)
        let left = rect.minX + rect.width * 0.08
        let right = rect.minX + rect.width * 0.46
        path.move(to: CGPoint(x: left, y: body.minY))
        path.addLine(to: CGPoint(x: left + tabHeight * 0.7, y: rect.minY))
        path.addLine(to: CGPoint(x: right - tabHeight * 0.7, y: rect.minY))
        path.addLine(to: CGPoint(x: right, y: body.minY))
        context.addPath(path)
        context.strokePath()
    }

    // MARK: - Ruled paper

    private static func drawRuled(
        _ border: BorderContent,
        in rect: CGRect,
        context: CGContext
    ) {
        let step = max(1, CGFloat(border.motifSize))
        context.stroke(rect)

        let inner = rect.insetBy(dx: step * 0.2, dy: step * 0.2)
        context.saveGState()
        context.clip(to: inner)
        context.setLineWidth(max(0.05, CGFloat(border.lineWidth) * 0.4))

        if border.kind == .dottedGrid {
            var y = inner.minY + step
            while y < inner.maxY {
                var x = inner.minX + step
                while x < inner.maxX {
                    let dot = CGRect(x: x - step * 0.05, y: y - step * 0.05,
                                     width: step * 0.1, height: step * 0.1)
                    context.fillEllipse(in: dot)
                    x += step
                }
                y += step
            }
            context.restoreGState()
            return
        }

        let path = CGMutablePath()
        var y = inner.minY + step
        while y < inner.maxY {
            path.move(to: CGPoint(x: inner.minX, y: y))
            path.addLine(to: CGPoint(x: inner.maxX, y: y))
            y += step
        }
        if border.kind != .notebook {
            // Notebook is ruled one way; grid and graph paper both ways.
            let columnStep = border.kind == .graph ? step : step * 1.6
            var x = inner.minX + columnStep
            while x < inner.maxX {
                path.move(to: CGPoint(x: x, y: inner.minY))
                path.addLine(to: CGPoint(x: x, y: inner.maxY))
                x += columnStep
            }
        }
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }

    /// Sprocket holes down both long edges.
    private static func drawFilmstrip(
        _ border: BorderContent,
        in rect: CGRect,
        context: CGContext
    ) {
        context.stroke(rect)
        let step = max(1.2, CGFloat(border.motifSize))
        let hole = step * 0.42
        let margin = step * 0.55
        var x = rect.minX + step * 0.8
        while x + hole < rect.maxX {
            for y in [rect.minY + margin - hole / 2, rect.maxY - margin - hole / 2] {
                context.stroke(CGRect(x: x, y: y, width: hole, height: hole))
            }
            x += step
        }
    }

    // MARK: - Profiles

    /// Styles that run a repeating profile along all four edges.
    private static func drawProfile(
        _ border: BorderContent,
        in rect: CGRect,
        context: CGContext
    ) {
        let step = max(0.5, CGFloat(border.motifSize))
        let path = CGMutablePath()

        for edge in Edge.allCases {
            let (from, to) = edge.endpoints(of: rect)
            let length = hypot(to.x - from.x, to.y - from.y)
            guard length > 0 else { continue }
            let count = max(1, Int((length / step).rounded()))
            let along = CGPoint(x: (to.x - from.x) / length, y: (to.y - from.y) / length)
            // Outward normal, consistent because the edges are walked clockwise.
            let normal = CGPoint(x: -along.y, y: along.x)
            let segment = length / CGFloat(count)
            let amplitude = segment * 0.5

            for index in 0 ..< count {
                let start = point(from, along, segment * CGFloat(index))
                let end = point(from, along, segment * CGFloat(index + 1))
                let mid = point(from, along, segment * (CGFloat(index) + 0.5))

                switch border.kind {
                case .scallop:
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, amplitude * 2))
                case .scallopInward:
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, -amplitude * 2))
                case .doubleScallop:
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, amplitude * 2))
                    let inner = offset(start, normal, -amplitude * 0.9)
                    let innerEnd = offset(end, normal, -amplitude * 0.9)
                    path.move(to: inner)
                    path.addQuadCurve(
                        to: innerEnd,
                        control: offset(mid, normal, amplitude * 1.1)
                    )
                case .wave:
                    let quarter = point(from, along, segment * (CGFloat(index) + 0.25))
                    let threeQuarter = point(from, along, segment * (CGFloat(index) + 0.75))
                    path.move(to: start)
                    path.addCurve(
                        to: end,
                        control1: offset(quarter, normal, amplitude),
                        control2: offset(threeQuarter, normal, -amplitude)
                    )
                case .zigzag:
                    path.move(to: start)
                    path.addLine(to: offset(mid, normal, amplitude))
                    path.addLine(to: end)
                case .ricRac:
                    path.move(to: offset(start, normal, -amplitude * 0.5))
                    path.addLine(to: offset(mid, normal, amplitude * 0.5))
                    path.addLine(to: offset(end, normal, -amplitude * 0.5))
                case .rope:
                    path.move(to: offset(start, normal, -amplitude * 0.6))
                    path.addLine(to: offset(end, normal, amplitude * 0.6))
                case .chain:
                    let box = CGRect(
                        x: mid.x - segment * 0.5, y: mid.y - segment * 0.5,
                        width: segment, height: segment
                    )
                    path.addEllipse(in: box.insetBy(dx: segment * 0.18, dy: segment * 0.3))
                case .loops:
                    path.move(to: start)
                    path.addCurve(
                        to: end,
                        control1: offset(start, normal, amplitude * 2.4),
                        control2: offset(end, normal, amplitude * 2.4)
                    )
                case .chevrons:
                    path.move(to: offset(start, normal, amplitude * 0.7))
                    path.addLine(to: offset(mid, normal, -amplitude * 0.7))
                    path.addLine(to: offset(end, normal, amplitude * 0.7))
                case .castle:
                    // Crenellations: up, across, down, across.
                    path.move(to: start)
                    path.addLine(to: offset(start, normal, amplitude))
                    path.addLine(to: offset(mid, normal, amplitude))
                    path.addLine(to: mid)
                    path.addLine(to: end)
                case .steps:
                    // A meander, drawn as one stroke per cell.
                    let h = amplitude
                    path.move(to: start)
                    path.addLine(to: offset(start, normal, h))
                    path.addLine(to: offset(point(from, along, segment * (CGFloat(index) + 0.7)), normal, h))
                    path.addLine(to: offset(point(from, along, segment * (CGFloat(index) + 0.7)), normal, h * 0.4))
                    path.addLine(to: offset(point(from, along, segment * (CGFloat(index) + 0.3)), normal, h * 0.4))
                    path.move(to: point(from, along, segment * (CGFloat(index) + 0.3)))
                    path.addLine(to: end)
                case .spikes:
                    path.move(to: start)
                    path.addLine(to: offset(mid, normal, amplitude * 1.6))
                    path.addLine(to: end)
                case .grass:
                    // A ground line with one blade per cell, leaning
                    // alternately. Three blades from a shared root read as an
                    // arrowhead, and curved ones as arches; this reads as grass.
                    path.move(to: start)
                    path.addLine(to: end)
                    let lean: CGFloat = index.isMultiple(of: 2) ? 0.3 : -0.3
                    path.move(to: mid)
                    path.addQuadCurve(
                        to: offset(
                            point(from, along, segment * (CGFloat(index) + 0.5 + lean)),
                            normal, amplitude * 1.5
                        ),
                        control: offset(mid, normal, amplitude)
                    )
                case .bubbles:
                    let radius = segment * 0.32
                    path.addEllipse(
                        in: CGRect(
                            x: mid.x - radius, y: mid.y - radius,
                            width: radius * 2, height: radius * 2
                        )
                    )
                default:
                    break
                }
            }
        }
        context.addPath(path)
        context.strokePath()
    }

    // MARK: - Flourishes

    /// The curly ones: stems, curls, swags and lace.
    ///
    /// All of them run the same walk as the profiles, but they draw *onto* a
    /// baseline rather than replacing it, which is what makes them read as
    /// ornament on an edge rather than as a wobbly edge.
    private static func drawFlourish(
        _ border: BorderContent,
        in rect: CGRect,
        context: CGContext
    ) {
        let step = max(1.0, CGFloat(border.motifSize) * 1.6)
        let path = CGMutablePath()

        for edge in Edge.allCases {
            let (from, to) = edge.endpoints(of: rect)
            let length = hypot(to.x - from.x, to.y - from.y)
            guard length > step else { continue }
            let count = max(1, Int((length / step).rounded()))
            let along = CGPoint(x: (to.x - from.x) / length, y: (to.y - from.y) / length)
            let normal = CGPoint(x: -along.y, y: along.x)
            let segment = length / CGFloat(count)
            let h = segment * 0.42

            for index in 0 ..< count {
                let i = CGFloat(index)
                let start = point(from, along, segment * i)
                let end = point(from, along, segment * (i + 1))
                let mid = point(from, along, segment * (i + 0.5))
                let flip: CGFloat = index.isMultiple(of: 2) ? 1 : -1

                switch border.kind {
                case .vine:
                    // A stem that waves, with a leaf hung off each crest.
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, h * flip))
                    addLeaf(
                        to: path, at: offset(mid, normal, h * flip * 0.55),
                        along: along, normal: normal, size: h * 0.62, side: flip
                    )
                case .ivy:
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, h * flip))
                    for side in [CGFloat(1), -1] {
                        addLeaf(
                            to: path,
                            at: offset(point(from, along, segment * (i + 0.3 + (side > 0 ? 0 : 0.4))),
                                       normal, h * 0.35 * side),
                            along: along, normal: normal, size: h * 0.5, side: side
                        )
                    }
                case .laurel:
                    // A straight stem with leaves on both sides, all leaning
                    // the same way, as a laurel wreath does.
                    path.move(to: start)
                    path.addLine(to: end)
                    for side in [CGFloat(1), -1] {
                        addLeaf(
                            to: path, at: offset(mid, normal, h * 0.18 * side),
                            along: along, normal: normal, size: h * 0.7, side: side
                        )
                    }
                case .rosevine:
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, h * flip))
                    let bloom = offset(mid, normal, h * flip * 0.6)
                    let r = h * 0.3
                    path.addEllipse(in: CGRect(x: bloom.x - r, y: bloom.y - r, width: r * 2, height: r * 2))
                    path.addEllipse(in: CGRect(
                        x: bloom.x - r * 0.45, y: bloom.y - r * 0.45,
                        width: r * 0.9, height: r * 0.9
                    ))
                case .curls:
                    path.move(to: start)
                    path.addLine(to: end)
                    addSpiral(
                        to: path, at: offset(mid, normal, h * 0.5),
                        radius: h * 0.55, turns: 1.4, clockwise: flip > 0
                    )
                case .swirls:
                    // Facing S-curves, each a pair of quarter turns.
                    path.move(to: start)
                    path.addCurve(
                        to: mid,
                        control1: offset(start, normal, h),
                        control2: offset(mid, normal, h)
                    )
                    path.addCurve(
                        to: end,
                        control1: offset(mid, normal, -h),
                        control2: offset(end, normal, -h)
                    )
                case .filigree:
                    path.move(to: start)
                    path.addQuadCurve(to: mid, control: offset(start, normal, h * 1.2))
                    path.addQuadCurve(to: end, control: offset(end, normal, h * 1.2))
                    addSpiral(
                        to: path, at: offset(mid, normal, h * 0.75),
                        radius: h * 0.34, turns: 1.1, clockwise: true
                    )
                case .lace:
                    // A scallop with a bead hung under each arch.
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, h * 2))
                    let bead = offset(mid, normal, h * 0.85)
                    let r = h * 0.16
                    path.addEllipse(in: CGRect(x: bead.x - r, y: bead.y - r, width: r * 2, height: r * 2))
                case .garland:
                    // Swags: each drapes inward and is pinned at both ends.
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, -h * 1.8))
                    for pin in [start, end] {
                        let r = h * 0.14
                        path.addEllipse(in: CGRect(x: pin.x - r, y: pin.y - r, width: r * 2, height: r * 2))
                    }
                case .petals:
                    // Two rows of scallops, the inner row offset by half a
                    // step, so the arcs interleave the way petals overlap.
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: offset(mid, normal, h * 2.2))
                    path.move(to: offset(mid, normal, -h * 0.5))
                    path.addQuadCurve(
                        to: offset(point(from, along, segment * (i + 1.5)), normal, -h * 0.5),
                        control: offset(end, normal, h * 1.1)
                    )
                case .ribbon:
                    // Two waves out of phase, so the band twists.
                    path.move(to: offset(start, normal, h * 0.5))
                    path.addQuadCurve(to: offset(end, normal, h * 0.5), control: offset(mid, normal, h * 1.3 * flip))
                    path.move(to: offset(start, normal, -h * 0.5))
                    path.addQuadCurve(to: offset(end, normal, -h * 0.5), control: offset(mid, normal, h * 0.3 * flip))
                default:
                    break
                }
            }
        }
        context.addPath(path)
        context.strokePath()
    }

    /// Four corner flourishes and nothing else.
    private static func drawOrnateCorners(
        _ border: BorderContent,
        in rect: CGRect,
        context: CGContext
    ) {
        let reach = min(rect.width, rect.height) * 0.3
        let path = CGMutablePath()

        for (corner, dx, dy) in [
            (CGPoint(x: rect.minX, y: rect.minY), CGFloat(1), CGFloat(1)),
            (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
            (CGPoint(x: rect.minX, y: rect.maxY), 1, -1),
            (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
        ] {
            let acrossEnd = CGPoint(x: corner.x + dx * reach, y: corner.y)
            let downEnd = CGPoint(x: corner.x, y: corner.y + dy * reach)
            path.move(to: acrossEnd)
            path.addQuadCurve(
                to: downEnd,
                control: CGPoint(x: corner.x + dx * reach * 0.16, y: corner.y + dy * reach * 0.16)
            )
            // A curl at each end, turning away from the corner.
            addSpiral(
                to: path,
                at: CGPoint(x: acrossEnd.x + dx * reach * 0.12, y: acrossEnd.y + dy * reach * 0.12),
                radius: reach * 0.15, turns: 1.2, clockwise: dx * dy > 0
            )
            addSpiral(
                to: path,
                at: CGPoint(x: downEnd.x + dx * reach * 0.12, y: downEnd.y + dy * reach * 0.12),
                radius: reach * 0.15, turns: 1.2, clockwise: dx * dy < 0
            )
        }
        context.addPath(path)
        context.strokePath()
    }

    /// An Archimedean spiral, as a run of short segments.
    private static func addSpiral(
        to path: CGMutablePath,
        at centre: CGPoint,
        radius: CGFloat,
        turns: CGFloat,
        clockwise: Bool
    ) {
        let steps = max(8, Int(turns * 14))
        let direction: CGFloat = clockwise ? 1 : -1
        for step in 0 ... steps {
            let t = CGFloat(step) / CGFloat(steps)
            let angle = t * turns * 2 * .pi * direction
            let r = radius * t
            let p = CGPoint(x: centre.x + cos(angle) * r, y: centre.y + sin(angle) * r)
            if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
    }

    /// A small pointed leaf hung off a stem.
    private static func addLeaf(
        to path: CGMutablePath,
        at base: CGPoint,
        along: CGPoint,
        normal: CGPoint,
        size: CGFloat,
        side: CGFloat
    ) {
        let tip = CGPoint(
            x: base.x + (along.x * 0.5 + normal.x * side) * size,
            y: base.y + (along.y * 0.5 + normal.y * side) * size
        )
        let bulge = size * 0.42
        path.move(to: base)
        path.addQuadCurve(
            to: tip,
            control: CGPoint(
                x: (base.x + tip.x) / 2 + along.x * bulge,
                y: (base.y + tip.y) / 2 + along.y * bulge
            )
        )
        path.addQuadCurve(
            to: base,
            control: CGPoint(
                x: (base.x + tip.x) / 2 - along.x * bulge,
                y: (base.y + tip.y) / 2 - along.y * bulge
            )
        )
    }

    // MARK: - Motifs

    private static func drawMotifs(
        _ border: BorderContent,
        in rect: CGRect,
        context: CGContext
    ) {
        guard let motif = border.kind.motif else { return }
        let size = max(0.6, CGFloat(border.motifSize))
        var placed: [CGPoint] = []

        for edge in Edge.allCases {
            let (from, to) = edge.endpoints(of: rect)
            let length = hypot(to.x - from.x, to.y - from.y)
            guard length > size else { continue }
            let count = max(1, Int((length / (size * 1.35)).rounded()))
            let along = CGPoint(x: (to.x - from.x) / length, y: (to.y - from.y) / length)
            let segment = length / CGFloat(count)
            for index in 0 ..< count {
                placed.append(point(from, along, segment * (CGFloat(index) + 0.5)))
            }
        }

        for centre in placed {
            let box = CGRect(
                x: centre.x - size / 2, y: centre.y - size / 2,
                width: size, height: size
            )
            BorderMotifRenderer.draw(motif, in: box, lineWidth: CGFloat(border.lineWidth), context: context)
        }
    }

    // MARK: - Geometry

    enum Edge: CaseIterable {
        case top, right, bottom, left

        /// Walked clockwise, so the outward normal is consistent all the way
        /// round and bumps never point into the label on one side.
        func endpoints(of rect: CGRect) -> (CGPoint, CGPoint) {
            switch self {
            case .top: (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY))
            case .right: (CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY))
            case .bottom: (CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY))
            case .left: (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.minY))
            }
        }
    }

    static func point(_ origin: CGPoint, _ direction: CGPoint, _ distance: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + direction.x * distance, y: origin.y + direction.y * distance)
    }

    static func offset(_ p: CGPoint, _ normal: CGPoint, _ amount: CGFloat) -> CGPoint {
        CGPoint(x: p.x + normal.x * amount, y: p.y + normal.y * amount)
    }
}
