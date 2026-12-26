import Foundation
import LabelKit

/// Parses the SVG path grammar into a ``VectorPath``.
///
/// The clipart catalogue is built from openly licensed icon sets, which are SVG.
/// Apple platforms have no SVG support, so rather than rasterise at build time —
/// which would tie every drawing to one size and one resolution — the outlines
/// are parsed once into plain path data that the renderer scales to whatever the
/// label needs.
///
/// This implements the full `d` grammar, including the two parts that trip up
/// naive parsers and appear constantly in real icon sets: implicit repeated
/// commands (`M 0 0 10 10 20 20` is a move then two lines) and elliptical arcs,
/// which have to be converted to cubics because no drawing API takes them in
/// SVG's parameterisation.
public enum SVGPathParser {
    public enum ParseError: Error, Hashable, Sendable {
        case unexpectedCharacter(Character, atIndex: Int)
        case missingParameters(command: Character, expected: Int, got: Int)
        case emptyPath
    }

    /// Parse a path's `d` attribute.
    public static func parse(_ definition: String) throws(ParseError) -> [VectorPath.Segment] {
        var scanner = Scanner(definition)
        var segments: [VectorPath.Segment] = []

        var current = LabelPoint.zero
        var subpathStart = LabelPoint.zero
        /// Reflection of the previous curve's second control point, for `S`/`T`.
        var lastCubicControl: LabelPoint?
        var lastQuadraticControl: LabelPoint?
        var previousCommand: Character?

        while let command = scanner.nextCommand(after: previousCommand) {
            let isRelative = command.isLowercase
            let absolute = Character(command.uppercased())

            func point(_ x: Double, _ y: Double) -> LabelPoint {
                isRelative ? LabelPoint(x: current.x + x, y: current.y + y) : LabelPoint(x: x, y: y)
            }

            switch absolute {
            case "M":
                let values = try scanner.numbers(2, for: command)
                current = point(values[0], values[1])
                subpathStart = current
                segments.append(.move(to: current))
                lastCubicControl = nil
                lastQuadraticControl = nil

            case "L":
                let values = try scanner.numbers(2, for: command)
                current = point(values[0], values[1])
                segments.append(.line(to: current))
                lastCubicControl = nil
                lastQuadraticControl = nil

            case "H":
                let values = try scanner.numbers(1, for: command)
                current = LabelPoint(x: isRelative ? current.x + values[0] : values[0], y: current.y)
                segments.append(.line(to: current))
                lastCubicControl = nil
                lastQuadraticControl = nil

            case "V":
                let values = try scanner.numbers(1, for: command)
                current = LabelPoint(x: current.x, y: isRelative ? current.y + values[0] : values[0])
                segments.append(.line(to: current))
                lastCubicControl = nil
                lastQuadraticControl = nil

            case "C":
                let values = try scanner.numbers(6, for: command)
                let control1 = point(values[0], values[1])
                let control2 = point(values[2], values[3])
                current = point(values[4], values[5])
                segments.append(.cubic(control1: control1, control2: control2, to: current))
                lastCubicControl = control2
                lastQuadraticControl = nil

            case "S":
                let values = try scanner.numbers(4, for: command)
                // The first control point mirrors the previous curve's second.
                let control1 = reflect(lastCubicControl, about: current)
                let control2 = point(values[0], values[1])
                current = point(values[2], values[3])
                segments.append(.cubic(control1: control1, control2: control2, to: current))
                lastCubicControl = control2
                lastQuadraticControl = nil

            case "Q":
                let values = try scanner.numbers(4, for: command)
                let control = point(values[0], values[1])
                current = point(values[2], values[3])
                segments.append(.quadratic(control: control, to: current))
                lastQuadraticControl = control
                lastCubicControl = nil

            case "T":
                let values = try scanner.numbers(2, for: command)
                let control = reflect(lastQuadraticControl, about: current)
                current = point(values[0], values[1])
                segments.append(.quadratic(control: control, to: current))
                lastQuadraticControl = control
                lastCubicControl = nil

            case "A":
                // Arc parameters cannot be read as seven plain numbers. The two
                // flags are single characters that may run straight into the
                // number after them with no separator: `A2 2 0 0022 17` is
                // flags 0 and 0 followed by the point (22, 17), not a flag of
                // 22. Reading them as numbers silently swallows the coordinate
                // and the arc collapses to nothing, which is how a large part of
                // an icon set turns into bare lines.
                let arc = try scanner.arcParameters(for: command)
                let end = point(arc.x, arc.y)
                segments.append(
                    contentsOf: arcSegments(
                        from: current,
                        to: end,
                        radiusX: arc.radiusX,
                        radiusY: arc.radiusY,
                        rotationDegrees: arc.rotation,
                        isLargeArc: arc.isLargeArc,
                        sweeps: arc.sweeps
                    )
                )
                current = end
                lastCubicControl = nil
                lastQuadraticControl = nil

            case "Z":
                segments.append(.close)
                current = subpathStart
                lastCubicControl = nil
                lastQuadraticControl = nil

            default:
                throw .unexpectedCharacter(command, atIndex: scanner.index)
            }

            previousCommand = command
        }

        guard !segments.isEmpty else { throw .emptyPath }
        return segments
    }

    /// Mirror `control` through `origin`, or return `origin` if there is none.
    private static func reflect(_ control: LabelPoint?, about origin: LabelPoint) -> LabelPoint {
        guard let control else { return origin }
        return LabelPoint(x: 2 * origin.x - control.x, y: 2 * origin.y - control.y)
    }

    // MARK: - Arcs

    /// Convert an SVG elliptical arc into cubic Bézier segments.
    ///
    /// Follows the endpoint-to-centre conversion in the SVG specification's
    /// implementation notes. The arc is split so no piece spans more than a
    /// quarter turn, which keeps the cubic approximation within a fraction of a
    /// device dot at any size a label reaches.
    static func arcSegments(
        from start: LabelPoint,
        to end: LabelPoint,
        radiusX: Double,
        radiusY: Double,
        rotationDegrees: Double,
        isLargeArc: Bool,
        sweeps: Bool
    ) -> [VectorPath.Segment] {
        // Degenerate cases the specification says to draw as a straight line.
        guard radiusX != 0, radiusY != 0 else { return [.line(to: end)] }
        if start == end { return [] }

        var rx = abs(radiusX)
        var ry = abs(radiusY)
        let phi = rotationDegrees * .pi / 180
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = (start.x - end.x) / 2
        let dy2 = (start.y - end.y) / 2
        let x1 = cosPhi * dx2 + sinPhi * dy2
        let y1 = -sinPhi * dx2 + cosPhi * dy2

        // Scale the radii up if they are too small to span the endpoints.
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 {
            let scale = lambda.squareRoot()
            rx *= scale
            ry *= scale
        }

        let numerator = max(
            0,
            rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        )
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var factor = denominator == 0 ? 0 : (numerator / denominator).squareRoot()
        if isLargeArc == sweeps { factor = -factor }

        let cx1 = factor * rx * y1 / ry
        let cy1 = -factor * ry * x1 / rx
        let cx = cosPhi * cx1 - sinPhi * cy1 + (start.x + end.x) / 2
        let cy = sinPhi * cx1 + cosPhi * cy1 + (start.y + end.y) / 2

        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let dot = ux * vx + uy * vy
            let length = (ux * ux + uy * uy).squareRoot() * (vx * vx + vy * vy).squareRoot()
            guard length > 0 else { return 0 }
            let value = min(1, max(-1, dot / length))
            let sign: Double = ux * vy - uy * vx < 0 ? -1 : 1
            return sign * acos(value)
        }

        let startAngle = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var sweep = angle(
            (x1 - cx1) / rx, (y1 - cy1) / ry,
            (-x1 - cx1) / rx, (-y1 - cy1) / ry
        )
        if !sweeps, sweep > 0 { sweep -= 2 * .pi }
        if sweeps, sweep < 0 { sweep += 2 * .pi }

        // A quarter turn per cubic keeps the approximation error negligible.
        let pieces = max(1, Int(ceil(abs(sweep) / (.pi / 2))))
        let delta = sweep / Double(pieces)
        // The magic constant that makes a cubic hug a circular arc.
        let alpha = 4.0 / 3.0 * tan(delta / 4)

        var segments: [VectorPath.Segment] = []
        var theta = startAngle

        for _ in 0 ..< pieces {
            let next = theta + delta

            func onArc(_ t: Double) -> LabelPoint {
                let x = cosPhi * rx * cos(t) - sinPhi * ry * sin(t) + cx
                let y = sinPhi * rx * cos(t) + cosPhi * ry * sin(t) + cy
                return LabelPoint(x: x, y: y)
            }
            func derivative(_ t: Double) -> LabelPoint {
                let x = -cosPhi * rx * sin(t) - sinPhi * ry * cos(t)
                let y = -sinPhi * rx * sin(t) + cosPhi * ry * cos(t)
                return LabelPoint(x: x, y: y)
            }

            let from = onArc(theta)
            let to = onArc(next)
            let fromDerivative = derivative(theta)
            let toDerivative = derivative(next)

            segments.append(
                .cubic(
                    control1: LabelPoint(
                        x: from.x + alpha * fromDerivative.x,
                        y: from.y + alpha * fromDerivative.y
                    ),
                    control2: LabelPoint(
                        x: to.x - alpha * toDerivative.x,
                        y: to.y - alpha * toDerivative.y
                    ),
                    to: to
                )
            )
            theta = next
        }

        return segments
    }

    // MARK: - Scanning

    /// A cursor over a path definition.
    private struct Scanner {
        private let characters: [Character]
        private(set) var index = 0

        init(_ string: String) {
            characters = Array(string)
        }

        /// The next command letter, or the implied repeat of the previous one.
        ///
        /// `M 0 0 10 10` means move then line; `L 0 0 1 1 2 2` is three lines.
        /// A parser that requires an explicit letter per command silently
        /// truncates a large fraction of real icon sets.
        mutating func nextCommand(after previous: Character?) -> Character? {
            skipSeparators()
            guard index < characters.count else { return nil }

            let character = characters[index]
            if character.isLetter {
                index += 1
                return character
            }

            guard let previous else { return nil }
            // An implicit repeat. After a move, the repeat is a line.
            switch previous {
            case "M": return "L"
            case "m": return "l"
            case "Z", "z": return nil
            default: return previous
            }
        }

        mutating func numbers(_ count: Int, for command: Character) throws(ParseError) -> [Double] {
            var values: [Double] = []
            values.reserveCapacity(count)
            for _ in 0 ..< count {
                guard let value = nextNumber() else {
                    throw .missingParameters(command: command, expected: count, got: values.count)
                }
                values.append(value)
            }
            return values
        }

        struct ArcParameters {
            let radiusX: Double
            let radiusY: Double
            let rotation: Double
            let isLargeArc: Bool
            let sweeps: Bool
            let x: Double
            let y: Double
        }

        mutating func arcParameters(for command: Character) throws(ParseError) -> ArcParameters {
            let radii = try numbers(3, for: command)
            guard let largeArc = nextFlag(), let sweep = nextFlag() else {
                throw .missingParameters(command: command, expected: 7, got: 3)
            }
            let end = try numbers(2, for: command)
            return ArcParameters(
                radiusX: radii[0],
                radiusY: radii[1],
                rotation: radii[2],
                isLargeArc: largeArc,
                sweeps: sweep,
                x: end[0],
                y: end[1]
            )
        }

        /// Read a single-character `0` or `1` flag.
        mutating func nextFlag() -> Bool? {
            skipSeparators()
            guard index < characters.count else { return nil }
            switch characters[index] {
            case "0": index += 1; return false
            case "1": index += 1; return true
            default: return nil
            }
        }

        mutating func skipSeparators() {
            while index < characters.count {
                let character = characters[index]
                if character == "," || character.isWhitespace {
                    index += 1
                } else {
                    break
                }
            }
        }

        mutating func nextNumber() -> Double? {
            skipSeparators()
            guard index < characters.count else { return nil }

            let start = index
            if characters[index] == "+" || characters[index] == "-" { index += 1 }

            var sawDigit = false
            while index < characters.count, characters[index].isNumber {
                index += 1
                sawDigit = true
            }
            if index < characters.count, characters[index] == "." {
                index += 1
                while index < characters.count, characters[index].isNumber {
                    index += 1
                    sawDigit = true
                }
            }
            guard sawDigit else {
                index = start
                return nil
            }

            // Exponent, which appears in machine-generated paths.
            if index < characters.count, characters[index] == "e" || characters[index] == "E" {
                let exponentStart = index
                index += 1
                if index < characters.count, characters[index] == "+" || characters[index] == "-" {
                    index += 1
                }
                var sawExponentDigit = false
                while index < characters.count, characters[index].isNumber {
                    index += 1
                    sawExponentDigit = true
                }
                if !sawExponentDigit { index = exponentStart }
            }

            return Double(String(characters[start ..< index]))
        }
    }
}
