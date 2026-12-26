import Foundation
import LabelKit

/// Reads a whole SVG file into a single flattened outline.
///
/// Icon sets are not all drawn the same way: Lucide draws with `<line>` and
/// `<circle>` primitives and relies on the stroke, Material Symbols emit one
/// filled `<path>`, Bootstrap mixes both. Everything is flattened to one
/// ``VectorPath`` here so the catalogue is uniform and the renderer has one
/// case to handle.
///
/// This is a build-time tool, not a general SVG engine: it reads geometry and
/// ignores presentation. Gradients, filters, masks and text are not supported,
/// because no icon in the bundled sets uses them and a label has no colour to
/// put them in anyway.
public enum SVGDocumentParser {
    public struct Result: Hashable, Sendable {
        public let path: VectorPath
        /// Whether the source drew with strokes rather than fills.
        ///
        /// A stroke-drawn icon has to be stroked when it is rendered, or it
        /// comes out as a solid blob; a fill-drawn one has to be filled, or it
        /// comes out hollow. Getting this wrong is the single most visible
        /// failure in a clipart pipeline.
        public let isStroked: Bool
        /// Stroke width in the source's own coordinate space.
        public let strokeWidth: Double

        public init(path: VectorPath, isStroked: Bool, strokeWidth: Double) {
            self.path = path
            self.isStroked = isStroked
            self.strokeWidth = strokeWidth
        }
    }

    public enum ParseError: Error, Hashable, Sendable {
        case noGeometry
        case invalidViewBox(String)
    }

    /// Parse SVG source into one outline.
    public static func parse(_ source: String) throws -> Result {
        let viewBox = try readViewBox(source)
        var segments: [VectorPath.Segment] = []

        // Presentation is read from the root element, which is where every icon
        // set in the catalogue puts it.
        let rootAttributes = attributes(ofFirstElement: "svg", in: source) ?? [:]
        let rootFill = rootAttributes["fill"]
        let rootStroke = rootAttributes["stroke"]
        let rootStrokeWidth = rootAttributes["stroke-width"].flatMap(Double.init)

        var sawStroke = rootStroke != nil && rootStroke != "none"
        var strokeWidth = rootStrokeWidth ?? 0
        var sawFill = rootFill != nil && rootFill != "none"

        for element in elements(in: source) {
            if let stroke = element.attributes["stroke"], stroke != "none" {
                sawStroke = true
                if let width = element.attributes["stroke-width"].flatMap(Double.init) {
                    strokeWidth = max(strokeWidth, width)
                }
            }
            if let fill = element.attributes["fill"], fill != "none" {
                sawFill = true
            }

            switch element.name {
            case "path":
                guard let definition = element.attributes["d"], !definition.isEmpty else { continue }
                if let parsed = try? SVGPathParser.parse(definition) {
                    segments.append(contentsOf: parsed)
                }

            case "circle":
                let cx = element.number("cx")
                let cy = element.number("cy")
                let r = element.number("r")
                guard r > 0 else { continue }
                segments.append(contentsOf: ellipse(cx: cx, cy: cy, rx: r, ry: r))

            case "ellipse":
                let rx = element.number("rx")
                let ry = element.number("ry")
                guard rx > 0, ry > 0 else { continue }
                segments.append(
                    contentsOf: ellipse(
                        cx: element.number("cx"), cy: element.number("cy"), rx: rx, ry: ry
                    )
                )

            case "rect":
                let width = element.number("width")
                let height = element.number("height")
                guard width > 0, height > 0 else { continue }
                segments.append(
                    contentsOf: rectangle(
                        x: element.number("x"),
                        y: element.number("y"),
                        width: width,
                        height: height,
                        radiusX: element.number("rx"),
                        radiusY: element.number("ry")
                    )
                )

            case "line":
                segments.append(.move(to: LabelPoint(x: element.number("x1"), y: element.number("y1"))))
                segments.append(.line(to: LabelPoint(x: element.number("x2"), y: element.number("y2"))))

            case "polyline", "polygon":
                guard let raw = element.attributes["points"] else { continue }
                let points = parsePoints(raw)
                guard points.count >= 2 else { continue }
                segments.append(.move(to: points[0]))
                for point in points.dropFirst() { segments.append(.line(to: point)) }
                if element.name == "polygon" { segments.append(.close) }

            default:
                continue
            }
        }

        guard !segments.isEmpty else { throw ParseError.noGeometry }

        // A file with an explicit stroke and no fill is stroke-drawn. One with
        // neither says nothing, and SVG's default is a black fill.
        let isStroked = sawStroke && !sawFill

        return Result(
            path: VectorPath(segments: segments, viewBox: viewBox, fillRule: .nonZero),
            isStroked: isStroked,
            strokeWidth: isStroked ? (strokeWidth > 0 ? strokeWidth : 2) : 0
        )
    }

    // MARK: - Primitives

    /// Four cubics approximating an ellipse.
    static func ellipse(cx: Double, cy: Double, rx: Double, ry: Double) -> [VectorPath.Segment] {
        // The constant that makes four cubics hug a circle to within 0.02%.
        let k = 0.5522847498307936
        let ox = rx * k
        let oy = ry * k

        return [
            .move(to: LabelPoint(x: cx - rx, y: cy)),
            .cubic(
                control1: LabelPoint(x: cx - rx, y: cy - oy),
                control2: LabelPoint(x: cx - ox, y: cy - ry),
                to: LabelPoint(x: cx, y: cy - ry)
            ),
            .cubic(
                control1: LabelPoint(x: cx + ox, y: cy - ry),
                control2: LabelPoint(x: cx + rx, y: cy - oy),
                to: LabelPoint(x: cx + rx, y: cy)
            ),
            .cubic(
                control1: LabelPoint(x: cx + rx, y: cy + oy),
                control2: LabelPoint(x: cx + ox, y: cy + ry),
                to: LabelPoint(x: cx, y: cy + ry)
            ),
            .cubic(
                control1: LabelPoint(x: cx - ox, y: cy + ry),
                control2: LabelPoint(x: cx - rx, y: cy + oy),
                to: LabelPoint(x: cx - rx, y: cy)
            ),
            .close,
        ]
    }

    static func rectangle(
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        radiusX: Double,
        radiusY: Double
    ) -> [VectorPath.Segment] {
        // SVG lets one radius stand in for the other when only one is given.
        var rx = radiusX > 0 ? radiusX : radiusY
        var ry = radiusY > 0 ? radiusY : radiusX
        rx = min(rx, width / 2)
        ry = min(ry, height / 2)

        guard rx > 0, ry > 0 else {
            return [
                .move(to: LabelPoint(x: x, y: y)),
                .line(to: LabelPoint(x: x + width, y: y)),
                .line(to: LabelPoint(x: x + width, y: y + height)),
                .line(to: LabelPoint(x: x, y: y + height)),
                .close,
            ]
        }

        let k = 0.5522847498307936
        let ox = rx * k
        let oy = ry * k

        return [
            .move(to: LabelPoint(x: x + rx, y: y)),
            .line(to: LabelPoint(x: x + width - rx, y: y)),
            .cubic(
                control1: LabelPoint(x: x + width - rx + ox, y: y),
                control2: LabelPoint(x: x + width, y: y + ry - oy),
                to: LabelPoint(x: x + width, y: y + ry)
            ),
            .line(to: LabelPoint(x: x + width, y: y + height - ry)),
            .cubic(
                control1: LabelPoint(x: x + width, y: y + height - ry + oy),
                control2: LabelPoint(x: x + width - rx + ox, y: y + height),
                to: LabelPoint(x: x + width - rx, y: y + height)
            ),
            .line(to: LabelPoint(x: x + rx, y: y + height)),
            .cubic(
                control1: LabelPoint(x: x + rx - ox, y: y + height),
                control2: LabelPoint(x: x, y: y + height - ry + oy),
                to: LabelPoint(x: x, y: y + height - ry)
            ),
            .line(to: LabelPoint(x: x, y: y + ry)),
            .cubic(
                control1: LabelPoint(x: x, y: y + ry - oy),
                control2: LabelPoint(x: x + rx - ox, y: y),
                to: LabelPoint(x: x + rx, y: y)
            ),
            .close,
        ]
    }

    static func parsePoints(_ raw: String) -> [LabelPoint] {
        let numbers = raw
            .split(whereSeparator: { $0 == "," || $0.isWhitespace })
            .compactMap { Double($0) }
        return stride(from: 0, to: numbers.count - 1, by: 2).map {
            LabelPoint(x: numbers[$0], y: numbers[$0 + 1])
        }
    }

    // MARK: - Lightweight element scanning

    struct Element {
        let name: String
        let attributes: [String: String]

        func number(_ key: String) -> Double {
            attributes[key].flatMap(Double.init) ?? 0
        }
    }

    /// The default coordinate space when a file declares none.
    static let defaultViewBox = LabelRect(x: 0, y: 0, width: 24, height: 24)

    static func readViewBox(_ source: String) throws -> LabelRect {
        // Attribute names are stored lower-cased, so this must ask for
        // "viewbox". Asking for "viewBox" silently misses every file and falls
        // back to a 24-unit box, which is right for Lucide and Tabler by
        // coincidence and wrong for OpenMoji at 72 and Bootstrap at 16 — the
        // drawings then come out at the wrong scale with no error anywhere.
        guard let raw = attributes(ofFirstElement: "svg", in: source)?["viewbox"] else {
            return defaultViewBox
        }
        let numbers = raw
            .split(whereSeparator: { $0 == "," || $0.isWhitespace })
            .compactMap { Double($0) }
        guard numbers.count == 4, numbers[2] > 0, numbers[3] > 0 else {
            throw ParseError.invalidViewBox(raw)
        }
        return LabelRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    static func attributes(ofFirstElement name: String, in source: String) -> [String: String]? {
        guard let range = source.range(of: "<\(name)") else { return nil }
        guard let end = source.range(of: ">", range: range.upperBound ..< source.endIndex) else {
            return nil
        }
        return parseAttributes(String(source[range.upperBound ..< end.lowerBound]))
    }

    /// Every element in the file, in document order.
    ///
    /// A hand-rolled scan rather than `XMLParser`: this runs over tens of
    /// thousands of files in the asset pipeline, the input is a narrow and
    /// well-formed subset, and the delegate-based parser is both slower here and
    /// far more code to drive.
    static func elements(in source: String) -> [Element] {
        var found: [Element] = []
        var index = source.startIndex

        while let open = source.range(of: "<", range: index ..< source.endIndex) {
            guard let close = source.range(of: ">", range: open.upperBound ..< source.endIndex) else {
                break
            }
            let body = String(source[open.upperBound ..< close.lowerBound])
            index = close.upperBound

            // Skip closing tags, comments, declarations and processing instructions.
            guard let first = body.first, first != "/", first != "!", first != "?" else { continue }

            let name = String(body.prefix(while: { !$0.isWhitespace && $0 != "/" }))
            guard !name.isEmpty else { continue }
            found.append(
                Element(
                    name: name.lowercased(),
                    attributes: parseAttributes(String(body.dropFirst(name.count)))
                )
            )
        }
        return found
    }

    static func parseAttributes(_ source: String) -> [String: String] {
        var attributes: [String: String] = [:]
        var index = source.startIndex

        while index < source.endIndex {
            // Name up to '='.
            guard let equals = source.range(of: "=", range: index ..< source.endIndex) else { break }
            let name = source[index ..< equals.lowerBound]
                .trimmingCharacters(in: .whitespacesAndNewlines)

            var valueStart = equals.upperBound
            while valueStart < source.endIndex, source[valueStart].isWhitespace {
                valueStart = source.index(after: valueStart)
            }
            guard valueStart < source.endIndex else { break }

            let quote = source[valueStart]
            guard quote == "\"" || quote == "'" else {
                index = valueStart
                continue
            }
            let contentStart = source.index(after: valueStart)
            guard let closing = source.range(
                of: String(quote), range: contentStart ..< source.endIndex
            ) else { break }

            if !name.isEmpty {
                attributes[name.lowercased()] = String(source[contentStart ..< closing.lowerBound])
            }
            index = closing.upperBound
        }
        return attributes
    }
}
