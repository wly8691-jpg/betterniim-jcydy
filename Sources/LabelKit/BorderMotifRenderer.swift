import CoreGraphics
import Foundation

/// The little drawings a motif border repeats.
///
/// Each is built to fill a unit box and is drawn at the size the border asks
/// for, so a row of daisies round a 12 mm tape is the same daisy as one round a
/// 75 mm badge, just fewer of them. Filled rather than stroked wherever the
/// shape reads better solid: a thermal head at 203 dpi renders a 2 mm outlined
/// flower as mush, and a solid one as a flower.
enum BorderMotifRenderer {
    static func draw(
        _ motif: BorderMotif,
        in box: CGRect,
        lineWidth: CGFloat,
        context: CGContext
    ) {
        let stroke = max(0.08, lineWidth * 0.7)
        switch motif {
        case .star, .heart, .diamond, .pennant:
            context.addPath(shapePath(motif, in: box))
            context.fillPath()

        case .bead:
            context.fillEllipse(in: box.insetBy(dx: box.width * 0.25, dy: box.height * 0.25))

        case .flower:
            drawFlower(petals: 5, in: box, context: context)
        case .daisy:
            drawFlower(petals: 8, in: box, context: context)

        case .leaf:
            context.addPath(leafPath(in: box))
            context.fillPath()
            // The vein, punched white. Drawn along the leaf's own axis, so it
            // stays inside the blade at any size.
            context.saveGState()
            context.setStrokeColor(gray: 1, alpha: 1)
            context.setLineWidth(max(0.06, box.width * 0.07))
            context.move(to: CGPoint(x: box.midX, y: box.maxY - box.height * 0.1))
            context.addLine(to: CGPoint(x: box.midX, y: box.minY + box.height * 0.18))
            context.strokePath()
            context.restoreGState()

        case .apple:
            let body = box.insetBy(dx: box.width * 0.08, dy: box.height * 0.14)
                .offsetBy(dx: 0, dy: box.height * 0.08)
            context.fillEllipse(in: body)
            // A notch out of the top, so it is an apple and not a ball.
            context.saveGState()
            context.setFillColor(gray: 1, alpha: 1)
            context.fillEllipse(
                in: CGRect(
                    x: box.midX - box.width * 0.1, y: body.minY - box.height * 0.06,
                    width: box.width * 0.2, height: box.height * 0.16
                )
            )
            context.restoreGState()
            context.setLineWidth(stroke)
            context.move(to: CGPoint(x: box.midX, y: body.minY + box.height * 0.02))
            context.addLine(to: CGPoint(x: box.midX + box.width * 0.06, y: box.minY))
            context.strokePath()

        case .pencil:
            let shaft = CGRect(
                x: box.minX + box.width * 0.3, y: box.minY + box.height * 0.28,
                width: box.width * 0.4, height: box.height * 0.62
            )
            context.fill(shaft)
            let tip = CGMutablePath()
            tip.move(to: CGPoint(x: shaft.minX, y: shaft.minY))
            tip.addLine(to: CGPoint(x: box.midX, y: box.minY))
            tip.addLine(to: CGPoint(x: shaft.maxX, y: shaft.minY))
            tip.closeSubpath()
            context.addPath(tip)
            context.fillPath()

        case .sun:
            let core = box.insetBy(dx: box.width * 0.22, dy: box.height * 0.22)
            context.fillEllipse(in: core)
            context.setLineWidth(stroke)
            let path = CGMutablePath()
            for ray in 0 ..< 8 {
                let angle = CGFloat(ray) * .pi / 4
                let direction = CGPoint(x: cos(angle), y: sin(angle))
                let centre = CGPoint(x: box.midX, y: box.midY)
                path.move(to: CGPoint(
                    x: centre.x + direction.x * box.width * 0.32,
                    y: centre.y + direction.y * box.height * 0.32
                ))
                path.addLine(to: CGPoint(
                    x: centre.x + direction.x * box.width * 0.46,
                    y: centre.y + direction.y * box.height * 0.46
                ))
            }
            context.addPath(path)
            context.strokePath()

        case .cloud:
            // Three lobes over a flat base. The base is what makes it a cloud
            // rather than a bunch of grapes.
            context.fillEllipse(in: CGRect(
                x: box.minX, y: box.midY - box.height * 0.02,
                width: box.width * 0.46, height: box.height * 0.46
            ))
            context.fillEllipse(in: CGRect(
                x: box.minX + box.width * 0.24, y: box.minY + box.height * 0.16,
                width: box.width * 0.52, height: box.height * 0.56
            ))
            context.fillEllipse(in: CGRect(
                x: box.maxX - box.width * 0.46, y: box.midY - box.height * 0.02,
                width: box.width * 0.46, height: box.height * 0.46
            ))
            context.fill(CGRect(
                x: box.minX + box.width * 0.1, y: box.midY + box.height * 0.08,
                width: box.width * 0.8, height: box.height * 0.24
            ))

        case .raindrop:
            let path = CGMutablePath()
            path.move(to: CGPoint(x: box.midX, y: box.minY))
            path.addQuadCurve(
                to: CGPoint(x: box.midX, y: box.maxY),
                control: CGPoint(x: box.maxX + box.width * 0.15, y: box.midY + box.height * 0.2)
            )
            path.addQuadCurve(
                to: CGPoint(x: box.midX, y: box.minY),
                control: CGPoint(x: box.minX - box.width * 0.15, y: box.midY + box.height * 0.2)
            )
            context.addPath(path)
            context.fillPath()

        case .snowflake:
            context.setLineWidth(stroke)
            let centre = CGPoint(x: box.midX, y: box.midY)
            let radius = min(box.width, box.height) * 0.46
            let path = CGMutablePath()
            for arm in 0 ..< 6 {
                let angle = CGFloat(arm) * .pi / 3
                let direction = CGPoint(x: cos(angle), y: sin(angle))
                let tip = CGPoint(
                    x: centre.x + direction.x * radius,
                    y: centre.y + direction.y * radius
                )
                path.move(to: centre)
                path.addLine(to: tip)
                // Barbs, two thirds out, at sixty degrees to the arm.
                let elbow = CGPoint(
                    x: centre.x + direction.x * radius * 0.6,
                    y: centre.y + direction.y * radius * 0.6
                )
                for sign in [CGFloat(1), -1] {
                    let barb = angle + sign * .pi / 3
                    path.move(to: elbow)
                    path.addLine(to: CGPoint(
                        x: elbow.x + cos(barb) * radius * 0.3,
                        y: elbow.y + sin(barb) * radius * 0.3
                    ))
                }
            }
            context.addPath(path)
            context.strokePath()

        case .paw:
            context.fillEllipse(in: CGRect(
                x: box.minX + box.width * 0.22, y: box.minY + box.height * 0.42,
                width: box.width * 0.56, height: box.height * 0.46
            ))
            for (dx, dy, scale) in [
                (0.04, 0.16, 0.24), (0.3, 0.02, 0.24), (0.62, 0.02, 0.24), (0.76, 0.2, 0.22),
            ] as [(CGFloat, CGFloat, CGFloat)] {
                context.fillEllipse(in: CGRect(
                    x: box.minX + box.width * dx, y: box.minY + box.height * dy,
                    width: box.width * scale, height: box.height * scale * 1.15
                ))
            }

        case .balloon:
            let body = CGRect(
                x: box.minX + box.width * 0.18, y: box.minY,
                width: box.width * 0.64, height: box.height * 0.72
            )
            context.fillEllipse(in: body)
            context.setLineWidth(stroke * 0.8)
            context.move(to: CGPoint(x: box.midX, y: body.maxY))
            context.addCurve(
                to: CGPoint(x: box.midX, y: box.maxY),
                control1: CGPoint(x: box.midX + box.width * 0.16, y: box.maxY - box.height * 0.16),
                control2: CGPoint(x: box.midX - box.width * 0.16, y: box.maxY - box.height * 0.08)
            )
            context.strokePath()

        case .bow:
            let knot = box.width * 0.14
            let left = CGMutablePath()
            left.move(to: CGPoint(x: box.midX, y: box.midY))
            left.addLine(to: CGPoint(x: box.minX, y: box.minY + box.height * 0.2))
            left.addLine(to: CGPoint(x: box.minX, y: box.maxY - box.height * 0.2))
            left.closeSubpath()
            let right = CGMutablePath()
            right.move(to: CGPoint(x: box.midX, y: box.midY))
            right.addLine(to: CGPoint(x: box.maxX, y: box.minY + box.height * 0.2))
            right.addLine(to: CGPoint(x: box.maxX, y: box.maxY - box.height * 0.2))
            right.closeSubpath()
            context.addPath(left)
            context.addPath(right)
            context.fillPath()
            context.fillEllipse(in: CGRect(
                x: box.midX - knot, y: box.midY - knot, width: knot * 2, height: knot * 2
            ))

        case .crown:
            let path = CGMutablePath()
            path.move(to: CGPoint(x: box.minX, y: box.maxY))
            path.addLine(to: CGPoint(x: box.minX, y: box.minY + box.height * 0.15))
            path.addLine(to: CGPoint(x: box.minX + box.width * 0.25, y: box.midY))
            path.addLine(to: CGPoint(x: box.midX, y: box.minY))
            path.addLine(to: CGPoint(x: box.maxX - box.width * 0.25, y: box.midY))
            path.addLine(to: CGPoint(x: box.maxX, y: box.minY + box.height * 0.15))
            path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            path.closeSubpath()
            context.addPath(path)
            context.fillPath()

        case .candy:
            context.fillEllipse(in: box.insetBy(dx: box.width * 0.2, dy: box.height * 0.14))
            let wrappers = CGMutablePath()
            wrappers.move(to: CGPoint(x: box.minX + box.width * 0.22, y: box.midY))
            wrappers.addLine(to: CGPoint(x: box.minX, y: box.minY + box.height * 0.24))
            wrappers.addLine(to: CGPoint(x: box.minX, y: box.maxY - box.height * 0.24))
            wrappers.closeSubpath()
            wrappers.move(to: CGPoint(x: box.maxX - box.width * 0.22, y: box.midY))
            wrappers.addLine(to: CGPoint(x: box.maxX, y: box.minY + box.height * 0.24))
            wrappers.addLine(to: CGPoint(x: box.maxX, y: box.maxY - box.height * 0.24))
            wrappers.closeSubpath()
            context.addPath(wrappers)
            context.fillPath()

        case .check:
            context.setLineWidth(max(0.12, lineWidth * 1.4))
            context.setLineCap(.round)
            context.move(to: CGPoint(x: box.minX + box.width * 0.12, y: box.midY))
            context.addLine(to: CGPoint(x: box.midX - box.width * 0.05, y: box.maxY - box.height * 0.18))
            context.addLine(to: CGPoint(x: box.maxX - box.width * 0.1, y: box.minY + box.height * 0.16))
            context.strokePath()

        case .plus:
            let arm = box.width * 0.22
            context.fill(CGRect(
                x: box.midX - arm / 2, y: box.minY + box.height * 0.12,
                width: arm, height: box.height * 0.76
            ))
            context.fill(CGRect(
                x: box.minX + box.width * 0.12, y: box.midY - arm / 2,
                width: box.width * 0.76, height: arm
            ))
        }
    }

    // MARK: - Paths

    /// Motifs that are already in the shape library.
    private static func shapePath(_ motif: BorderMotif, in box: CGRect) -> CGPath {
        let kind: ShapeKind = switch motif {
        case .star: .star
        case .heart: .heart
        case .diamond: .diamond
        default: .triangle
        }
        return ShapeRenderer.makePath(ShapeContent(kind: kind), in: box)
    }

    private static func drawFlower(petals: Int, in box: CGRect, context: CGContext) {
        let centre = CGPoint(x: box.midX, y: box.midY)
        let orbit = min(box.width, box.height) * 0.29
        let petal = min(box.width, box.height) * 0.23
        for index in 0 ..< petals {
            let angle = CGFloat(index) * 2 * .pi / CGFloat(petals)
            let at = CGPoint(x: centre.x + cos(angle) * orbit, y: centre.y + sin(angle) * orbit)
            context.fillEllipse(in: CGRect(
                x: at.x - petal, y: at.y - petal, width: petal * 2, height: petal * 2
            ))
        }
        // The eye, punched white so the petals read as separate.
        context.saveGState()
        context.setFillColor(gray: 1, alpha: 1)
        let eye = min(box.width, box.height) * 0.15
        context.fillEllipse(in: CGRect(
            x: centre.x - eye, y: centre.y - eye, width: eye * 2, height: eye * 2
        ))
        context.restoreGState()
    }

    /// An upright pointed oval: a leaf shape that survives being 3 mm tall.
    private static func leafPath(in box: CGRect) -> CGPath {
        let path = CGMutablePath()
        let tip = CGPoint(x: box.midX, y: box.minY)
        let stem = CGPoint(x: box.midX, y: box.maxY)
        path.move(to: stem)
        path.addQuadCurve(to: tip, control: CGPoint(x: box.minX - box.width * 0.1, y: box.midY))
        path.addQuadCurve(to: stem, control: CGPoint(x: box.maxX + box.width * 0.1, y: box.midY))
        path.closeSubpath()
        return path
    }
}
