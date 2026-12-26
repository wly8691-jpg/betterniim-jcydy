import Foundation
import LabelKit

/// Serialises a ``VectorPath`` back to the SVG path grammar.
///
/// The catalogue stores outlines as `d` strings rather than as encoded
/// structures. That is a deliberate trade: the grammar is already a dense
/// notation for exactly this data, it stays readable when someone opens the
/// blob to check a drawing, and the parser that reads it back is exercised on
/// every icon the app draws rather than on a handful of test fixtures.
public enum SVGPathWriter {
    /// Write segments as a path definition.
    ///
    /// - Parameter precision: decimal places to keep. Three is well under a
    ///   printer dot at any size a label reaches, and roughly halves the blob
    ///   against the six-place output most icon sets ship.
    public static func write(_ segments: [VectorPath.Segment], precision: Int = 3) -> String {
        var output = ""
        output.reserveCapacity(segments.count * 12)

        func number(_ value: Double) -> String {
            let scale = pow(10.0, Double(precision))
            let rounded = (value * scale).rounded() / scale
            if rounded == rounded.rounded(), abs(rounded) < 1e15 {
                return String(Int(rounded))
            }
            var text = String(format: "%.\(precision)f", rounded)
            // Trim trailing zeros; "1.500" and "1.5" draw the same line.
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
            return text
        }

        func append(_ command: String, _ values: [Double]) {
            if !output.isEmpty, !output.hasSuffix(" ") { output.append(" ") }
            output.append(command)
            for value in values {
                let text = number(value)
                // A negative number needs no separator: the minus sign is one.
                if !text.hasPrefix("-") { output.append(" ") }
                output.append(text)
            }
        }

        for segment in segments {
            switch segment {
            case let .move(point):
                append("M", [point.x, point.y])
            case let .line(point):
                append("L", [point.x, point.y])
            case let .quadratic(control, point):
                append("Q", [control.x, control.y, point.x, point.y])
            case let .cubic(control1, control2, point):
                append("C", [control1.x, control1.y, control2.x, control2.y, point.x, point.y])
            case .close:
                append("Z", [])
            }
        }

        return output.trimmingCharacters(in: .whitespaces)
    }
}
