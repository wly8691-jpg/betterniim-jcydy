import CoreGraphics
import Foundation

/// Draws the geometric primitives.
///
/// Fills are patterns rather than greys, because a thermal head has no greys:
/// a "50%" fill is a real checkerboard of dots, drawn at print resolution, and
/// what comes out is a stable, repeatable texture rather than whatever the
/// ditherer happened to make of a flat mid-tone.
public enum ShapeRenderer {
    public static func draw(_ shape: ShapeContent, in frame: CGRect, context: CGContext) {
        guard frame.width > 0, frame.height > 0 else { return }
        let path = makePath(shape, in: frame)

        if shape.fill != .none {
            context.saveGState()
            context.addPath(path)
            context.clip()
            fill(shape.fill, in: frame, context: context)
            context.restoreGState()
        }

        if shape.stroke.width > 0 {
            context.saveGState()
            context.addPath(path)
            context.setStrokeColor(gray: 0, alpha: 1)
            context.setLineWidth(CGFloat(shape.stroke.width))
            context.setLineJoin(.round)
            if !shape.stroke.dashPattern.isEmpty {
                context.setLineDash(
                    phase: 0,
                    lengths: shape.stroke.dashPattern.map { CGFloat($0) }
                )
            }
            context.strokePath()
            context.restoreGState()
        }
    }

    public static func drawLine(_ line: LineContent, in frame: CGRect, context: CGContext) {
        guard line.stroke.width > 0 else { return }
        context.saveGState()
        context.setStrokeColor(gray: 0, alpha: 1)
        context.setLineWidth(CGFloat(line.stroke.width))
        context.setLineCap(.round)
        if !line.stroke.dashPattern.isEmpty {
            context.setLineDash(phase: 0, lengths: line.stroke.dashPattern.map { CGFloat($0) })
        }

        let radians = CGFloat(line.angle * .pi / 180)
        let length = frame.width

        for index in 0 ..< line.repeatCount {
            let offset = CGFloat(index) * CGFloat(line.repeatSpacing)
            let startY = frame.minY + offset
            guard startY <= frame.maxY + 0.001 else { break }
            let start = CGPoint(x: frame.minX, y: startY)
            let end = CGPoint(
                x: start.x + length * cos(radians),
                y: start.y + length * sin(radians)
            )
            context.move(to: start)
            context.addLine(to: end)
        }
        context.strokePath()
        context.restoreGState()
    }

    // MARK: - Paths

    static func makePath(_ shape: ShapeContent, in frame: CGRect) -> CGPath {
        switch shape.kind {
        case .rectangle:
            return CGPath(rect: frame, transform: nil)

        case .roundedRectangle:
            let radius = shape.stroke.cornerRadius > 0
                ? CGFloat(shape.stroke.cornerRadius)
                : min(frame.width, frame.height) * 0.15
            return CGPath(
                roundedRect: frame,
                cornerWidth: min(radius, frame.width / 2),
                cornerHeight: min(radius, frame.height / 2),
                transform: nil
            )

        case .ellipse:
            return CGPath(ellipseIn: frame, transform: nil)

        case .triangle:
            return polygon([
                CGPoint(x: frame.midX, y: frame.minY),
                CGPoint(x: frame.maxX, y: frame.maxY),
                CGPoint(x: frame.minX, y: frame.maxY),
            ])

        case .diamond:
            return polygon([
                CGPoint(x: frame.midX, y: frame.minY),
                CGPoint(x: frame.maxX, y: frame.midY),
                CGPoint(x: frame.midX, y: frame.maxY),
                CGPoint(x: frame.minX, y: frame.midY),
            ])

        case .star:
            return star(in: frame, points: max(3, shape.pointCount))

        case .hexagon:
            return regularPolygon(in: frame, sides: 6, rotation: 0)

        case .arrow:
            return arrow(in: frame)

        case .speechBubble:
            return speechBubble(in: frame)

        case .heart:
            return heart(in: frame)

        case .cloud:
            return cloud(in: frame)

        case .shield:
            return shield(in: frame)

        case .banner:
            return banner(in: frame)
        }
    }

    private static func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }

    private static func regularPolygon(in frame: CGRect, sides: Int, rotation: CGFloat) -> CGPath {
        let radiusX = frame.width / 2
        let radiusY = frame.height / 2
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        let points = (0 ..< sides).map { index -> CGPoint in
            let angle = rotation - .pi / 2 + CGFloat(index) * 2 * .pi / CGFloat(sides)
            return CGPoint(
                x: centre.x + radiusX * cos(angle),
                y: centre.y + radiusY * sin(angle)
            )
        }
        return polygon(points)
    }

    private static func star(in frame: CGRect, points: Int) -> CGPath {
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        let outerX = frame.width / 2
        let outerY = frame.height / 2
        // 0.382 is the golden-ratio inner radius that makes a five-pointed star
        // read as the familiar shape rather than as a spiky blob.
        let innerRatio: CGFloat = points == 5 ? 0.382 : 0.5

        var vertices: [CGPoint] = []
        for index in 0 ..< (points * 2) {
            let isOuter = index % 2 == 0
            let scale = isOuter ? 1 : innerRatio
            let angle = -CGFloat.pi / 2 + CGFloat(index) * .pi / CGFloat(points)
            vertices.append(
                CGPoint(
                    x: centre.x + outerX * scale * cos(angle),
                    y: centre.y + outerY * scale * sin(angle)
                )
            )
        }
        return polygon(vertices)
    }

    private static func arrow(in frame: CGRect) -> CGPath {
        let headWidth = frame.width * 0.4
        let shaftTop = frame.minY + frame.height * 0.3
        let shaftBottom = frame.maxY - frame.height * 0.3
        return polygon([
            CGPoint(x: frame.minX, y: shaftTop),
            CGPoint(x: frame.maxX - headWidth, y: shaftTop),
            CGPoint(x: frame.maxX - headWidth, y: frame.minY),
            CGPoint(x: frame.maxX, y: frame.midY),
            CGPoint(x: frame.maxX - headWidth, y: frame.maxY),
            CGPoint(x: frame.maxX - headWidth, y: shaftBottom),
            CGPoint(x: frame.minX, y: shaftBottom),
        ])
    }

    private static func speechBubble(in frame: CGRect) -> CGPath {
        let bodyHeight = frame.height * 0.78
        let body = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: bodyHeight)
        let radius = min(body.width, body.height) * 0.18

        let path = CGMutablePath()
        path.addRoundedRect(in: body, cornerWidth: radius, cornerHeight: radius)
        // Tail on the lower left, where a comic-strip bubble puts it.
        path.move(to: CGPoint(x: frame.minX + frame.width * 0.22, y: body.maxY - 0.01))
        path.addLine(to: CGPoint(x: frame.minX + frame.width * 0.18, y: frame.maxY))
        path.addLine(to: CGPoint(x: frame.minX + frame.width * 0.40, y: body.maxY - 0.01))
        path.closeSubpath()
        return path
    }

    private static func heart(in frame: CGRect) -> CGPath {
        let path = CGMutablePath()
        let width = frame.width
        let height = frame.height
        let bottom = CGPoint(x: frame.midX, y: frame.maxY)

        path.move(to: bottom)
        path.addCurve(
            to: CGPoint(x: frame.minX, y: frame.minY + height * 0.28),
            control1: CGPoint(x: frame.midX - width * 0.32, y: frame.maxY - height * 0.28),
            control2: CGPoint(x: frame.minX, y: frame.minY + height * 0.62)
        )
        path.addArc(
            center: CGPoint(x: frame.minX + width * 0.25, y: frame.minY + height * 0.28),
            radius: width * 0.25,
            startAngle: .pi,
            endAngle: 0,
            clockwise: false
        )
        path.addArc(
            center: CGPoint(x: frame.minX + width * 0.75, y: frame.minY + height * 0.28),
            radius: width * 0.25,
            startAngle: .pi,
            endAngle: 0,
            clockwise: false
        )
        path.addCurve(
            to: bottom,
            control1: CGPoint(x: frame.maxX, y: frame.minY + height * 0.62),
            control2: CGPoint(x: frame.midX + width * 0.32, y: frame.maxY - height * 0.28)
        )
        path.closeSubpath()
        return path
    }

    private static func cloud(in frame: CGRect) -> CGPath {
        let path = CGMutablePath()
        let width = frame.width
        let height = frame.height
        // Four overlapping discs on a flat base, which is enough to read as a
        // cloud at label sizes without needing a real outline.
        let bumps: [(x: Double, y: Double, r: Double)] = [
            (0.24, 0.60, 0.24), (0.44, 0.42, 0.30), (0.68, 0.50, 0.26), (0.84, 0.66, 0.18),
        ]
        for bump in bumps {
            path.addEllipse(
                in: CGRect(
                    x: frame.minX + width * (bump.x - bump.r),
                    y: frame.minY + height * (bump.y - bump.r * width / height),
                    width: width * bump.r * 2,
                    height: width * bump.r * 2
                )
            )
        }
        path.addRect(
            CGRect(
                x: frame.minX + width * 0.14,
                y: frame.minY + height * 0.58,
                width: width * 0.74,
                height: height * 0.34
            )
        )
        return path
    }

    private static func shield(in frame: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: frame.minX, y: frame.minY))
        path.addLine(to: CGPoint(x: frame.maxX, y: frame.minY))
        path.addLine(to: CGPoint(x: frame.maxX, y: frame.minY + frame.height * 0.55))
        path.addQuadCurve(
            to: CGPoint(x: frame.midX, y: frame.maxY),
            control: CGPoint(x: frame.maxX, y: frame.minY + frame.height * 0.88)
        )
        path.addQuadCurve(
            to: CGPoint(x: frame.minX, y: frame.minY + frame.height * 0.55),
            control: CGPoint(x: frame.minX, y: frame.minY + frame.height * 0.88)
        )
        path.closeSubpath()
        return path
    }

    private static func banner(in frame: CGRect) -> CGPath {
        let notch = frame.width * 0.12
        return polygon([
            CGPoint(x: frame.minX, y: frame.minY),
            CGPoint(x: frame.maxX, y: frame.minY),
            CGPoint(x: frame.maxX - notch, y: frame.midY),
            CGPoint(x: frame.maxX, y: frame.maxY),
            CGPoint(x: frame.minX, y: frame.maxY),
            CGPoint(x: frame.minX + notch, y: frame.midY),
        ])
    }

    // MARK: - Fills

    static func fill(_ style: FillStyle, in frame: CGRect, context: CGContext) {
        context.setFillColor(gray: 0, alpha: 1)

        switch style {
        case .none:
            return

        case .solid:
            context.fill(frame)

        case .halftone25, .halftone50, .halftone75:
            // Drawn as discrete dots on a fixed grid rather than as a grey, so
            // the texture is identical every time and at every resolution.
            let pitch: CGFloat = 0.5
            let radius: CGFloat = switch style {
            case .halftone25: 0.10
            case .halftone75: 0.20
            default: 0.15
            }
            var row = 0
            var y = frame.minY
            while y < frame.maxY {
                let offset: CGFloat = row % 2 == 0 ? 0 : pitch / 2
                var x = frame.minX + offset
                while x < frame.maxX {
                    context.fillEllipse(
                        in: CGRect(x: x, y: y, width: radius * 2, height: radius * 2)
                    )
                    x += pitch
                }
                y += pitch
                row += 1
            }

        case .horizontalStripes:
            stripes(in: frame, context: context, spacing: 0.8, thickness: 0.3, angle: 0)

        case .verticalStripes:
            stripes(in: frame, context: context, spacing: 0.8, thickness: 0.3, angle: .pi / 2)

        case .diagonalStripes:
            stripes(in: frame, context: context, spacing: 0.9, thickness: 0.3, angle: .pi / 4)

        case .crosshatch:
            stripes(in: frame, context: context, spacing: 0.9, thickness: 0.25, angle: .pi / 4)
            stripes(in: frame, context: context, spacing: 0.9, thickness: 0.25, angle: -.pi / 4)
        }
    }

    private static func stripes(
        in frame: CGRect,
        context: CGContext,
        spacing: CGFloat,
        thickness: CGFloat,
        angle: CGFloat
    ) {
        context.saveGState()
        context.setStrokeColor(gray: 0, alpha: 1)
        context.setLineWidth(thickness)

        // Cover the frame's diagonal so a rotated stripe set still reaches every
        // corner.
        let span = sqrt(frame.width * frame.width + frame.height * frame.height)
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        var offset = -span / 2
        while offset <= span / 2 {
            let dx = cos(angle) * span / 2
            let dy = sin(angle) * span / 2
            let nx = -sin(angle) * offset
            let ny = cos(angle) * offset
            context.move(to: CGPoint(x: centre.x + nx - dx, y: centre.y + ny - dy))
            context.addLine(to: CGPoint(x: centre.x + nx + dx, y: centre.y + ny + dy))
            offset += spacing
        }
        context.strokePath()
        context.restoreGState()
    }
}
