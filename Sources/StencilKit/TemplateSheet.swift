import Foundation
import LabelKit

/// A small layout helper for writing templates.
///
/// Templates are laid out by taking bands off a shrinking content area rather
/// than by naming coordinates. That is what lets one definition produce a
/// sensible label at 40×12 mm and at 70×54 mm: nothing in the design knows how
/// big it is, only what proportion of the remaining space it wants.
public struct TemplateSheet {
    public private(set) var document: LabelDocument
    /// The space not yet used.
    public private(set) var area: LabelRect

    public init(
        size: LabelSize,
        name: String = "",
        margin: Double? = nil
    ) {
        // The margin scales with the label: 1 mm on a 12 mm tape is a tenth of
        // its height, and on a 54 mm badge it is invisible.
        let inset = margin ?? min(2.0, max(0.8, min(size.width, size.height) * 0.06))
        document = LabelDocument(
            name: name,
            size: size,
            margins: LabelInsets(all: inset)
        )
        area = document.contentBounds
    }

    public enum Edge { case top, bottom, leading, trailing }

    /// Take a band off one edge, leaving the rest.
    public mutating func take(_ amount: Double, from edge: Edge = .top) -> LabelRect {
        switch edge {
        case .top:
            let height = min(amount, area.height)
            let band = LabelRect(x: area.x, y: area.y, width: area.width, height: height)
            area = LabelRect(
                x: area.x, y: area.y + height, width: area.width, height: area.height - height
            )
            return band
        case .bottom:
            let height = min(amount, area.height)
            let band = LabelRect(
                x: area.x, y: area.maxY - height, width: area.width, height: height
            )
            area = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height - height)
            return band
        case .leading:
            let width = min(amount, area.width)
            let band = LabelRect(x: area.x, y: area.y, width: width, height: area.height)
            area = LabelRect(
                x: area.x + width, y: area.y, width: area.width - width, height: area.height
            )
            return band
        case .trailing:
            let width = min(amount, area.width)
            let band = LabelRect(x: area.maxX - width, y: area.y, width: width, height: area.height)
            area = LabelRect(x: area.x, y: area.y, width: area.width - width, height: area.height)
            return band
        }
    }

    /// Take a fraction of the remaining space off one edge.
    public mutating func takeFraction(_ fraction: Double, from edge: Edge = .top) -> LabelRect {
        let amount = switch edge {
        case .top, .bottom: area.height * fraction
        case .leading, .trailing: area.width * fraction
        }
        return take(amount, from: edge)
    }

    /// Drop a gap without drawing anything in it.
    public mutating func gap(_ amount: Double, from edge: Edge = .top) {
        _ = take(amount, from: edge)
    }

    /// Everything that is left.
    public mutating func rest() -> LabelRect {
        defer { area = LabelRect(x: area.x, y: area.maxY, width: area.width, height: 0) }
        return area
    }

    // MARK: - Content

    @discardableResult
    public mutating func add(
        _ content: ElementContent,
        in frame: LabelRect,
        rotation: Double = 0,
        name: String? = nil
    ) -> UUID {
        let element = LabelElement(
            frame: frame, rotation: rotation, content: content, name: name
        )
        document.add(element)
        return element.id
    }

    /// A line of text sized to its band.
    ///
    /// Point size is derived from the band's height rather than fixed, and
    /// auto-shrink is left on, so a long name gets smaller instead of running
    /// off the label.
    @discardableResult
    public mutating func text(
        _ string: String,
        in frame: LabelRect,
        bold: Bool = false,
        italic: Bool = false,
        uppercase: Bool = false,
        alignment: HorizontalAlignment = .center,
        verticalAlignment: VerticalAlignment = .middle,
        inverted: Bool = false,
        font: String? = nil,
        sizeFraction: Double = 0.78,
        minimumSize: Double = 4,
        wraps: Bool = true,
        rotation: Double = 0
    ) -> UUID {
        // Millimetres to points: a band 6 mm tall holds roughly 17 pt of type.
        let points = frame.height * sizeFraction * 72 / 25.4
        return add(
            .text(
                TextContent(
                    string: string,
                    fontIdentifier: font,
                    fontSize: points,
                    isBold: bold,
                    isItalic: italic,
                    horizontalAlignment: alignment,
                    verticalAlignment: verticalAlignment,
                    autoShrink: true,
                    minimumFontSize: minimumSize,
                    isInverted: inverted,
                    isUppercased: uppercase,
                    wraps: wraps
                )
            ),
            in: frame,
            rotation: rotation
        )
    }

    /// A rule across a band.
    @discardableResult
    public mutating func rule(
        in frame: LabelRect,
        weight: Double = 0.3,
        dashed: Bool = false
    ) -> UUID {
        add(
            .line(
                LineContent(
                    stroke: StrokeStyle(
                        width: weight,
                        dashPattern: dashed ? [1.0, 1.0] : []
                    )
                )
            ),
            in: LabelRect(x: frame.x, y: frame.midY, width: frame.width, height: 0.1)
        )
    }

    /// A border around the whole label, inside the margins.
    @discardableResult
    public mutating func border(
        style: BorderStyle = .plain,
        inset: Double = 0
    ) -> UUID? {
        guard style != .none else { return nil }
        let frame = document.contentBounds.inset(by: inset)
        guard frame.width > 0, frame.height > 0 else { return nil }

        let stroke: StrokeStyle = switch style {
        case .none: .none
        case .plain: StrokeStyle(width: 0.4)
        case .bold: StrokeStyle(width: 0.9)
        case .hairline: StrokeStyle(width: 0.2)
        case .rounded: StrokeStyle(width: 0.4, cornerRadius: min(frame.width, frame.height) * 0.12)
        case .dashed: StrokeStyle(width: 0.35, dashPattern: [1.2, 0.9])
        case .cut: .cutLine
        }

        let kind: ShapeKind = (style == .rounded || style == .cut) ? .roundedRectangle : .rectangle
        return add(
            .shape(ShapeContent(kind: kind, fill: .none, stroke: stroke)), in: frame
        )
    }

    /// A solid band, for a reversed heading.
    @discardableResult
    public mutating func fill(_ frame: LabelRect, style: FillStyle = .solid) -> UUID {
        add(.shape(ShapeContent(kind: .rectangle, fill: style, stroke: .none)), in: frame)
    }

    @discardableResult
    public mutating func qr(_ value: String, in frame: LabelRect) -> UUID {
        // Square and centred: a stretched QR code will not scan.
        let side = min(frame.width, frame.height)
        return add(
            .qrCode(QRContent(value: value, correctionLevel: .medium, quietZoneModules: 1)),
            in: LabelRect(
                x: frame.x + (frame.width - side) / 2,
                y: frame.y + (frame.height - side) / 2,
                width: side,
                height: side
            )
        )
    }

    @discardableResult
    public mutating func barcode(
        _ value: String,
        in frame: LabelRect,
        symbology: BarcodeSymbology = .code128,
        showsText: Bool = true
    ) -> UUID {
        add(
            .barcode(
                BarcodeContent(
                    value: value,
                    symbology: symbology,
                    showsText: showsText,
                    textFontSize: max(4, frame.height * 0.18 * 72 / 25.4),
                    barHeightFraction: showsText ? 0.72 : 1.0
                )
            ),
            in: frame
        )
    }

    /// A drawing from the clipart catalogue, drawn the way its set intends.
    @discardableResult
    public mutating func symbol(
        _ identifier: String,
        in frame: LabelRect,
        catalogue: ClipartCatalog = .shared
    ) -> UUID? {
        guard let content = catalogue.symbolContent(for: identifier) else { return nil }
        let side = min(frame.width, frame.height)
        return add(
            .symbol(content),
            in: LabelRect(
                x: frame.x + (frame.width - side) / 2,
                y: frame.y + (frame.height - side) / 2,
                width: side,
                height: side
            )
        )
    }

    /// A row of empty boxes, for a checklist or a points card.
    public mutating func checkboxes(
        count: Int,
        in frame: LabelRect,
        rounded: Bool = false
    ) {
        guard count > 0 else { return }
        let side = min(frame.height, frame.width / Double(count) - 0.6)
        guard side > 0.5 else { return }
        let spacing = (frame.width - side * Double(count)) / Double(max(1, count - 1))

        for index in 0 ..< count {
            let x = count == 1
                ? frame.midX - side / 2
                : frame.x + Double(index) * (side + spacing)
            add(
                .shape(
                    ShapeContent(
                        kind: rounded ? .roundedRectangle : .rectangle,
                        fill: .none,
                        stroke: StrokeStyle(width: 0.3, cornerRadius: rounded ? side * 0.25 : 0)
                    )
                ),
                in: LabelRect(x: x, y: frame.midY - side / 2, width: side, height: side)
            )
        }
    }

    /// Writing lines, for a label a child fills in by hand.
    public mutating func writingLines(count: Int, in frame: LabelRect) {
        guard count > 0 else { return }
        let spacing = frame.height / Double(count + 1)
        for index in 1 ... count {
            add(
                .line(LineContent(stroke: StrokeStyle(width: 0.25))),
                in: LabelRect(
                    x: frame.x,
                    y: frame.y + spacing * Double(index),
                    width: frame.width,
                    height: 0.1
                )
            )
        }
    }

    public mutating func setInverted(_ inverted: Bool) {
        document.isInverted = inverted
    }

    public mutating func setTags(_ tags: [String]) {
        document.tags = tags
    }

    public func finished() -> LabelDocument { document }
}

/// Border treatments a template can offer as a style choice.
public enum BorderStyle: String, CaseIterable, Hashable, Sendable {
    case none
    case hairline
    case plain
    case bold
    case rounded
    case dashed
    /// A dashed rounded rule that reads as "cut here".
    case cut

    public var englishName: String {
        switch self {
        case .none: "None"
        case .hairline: "Hairline"
        case .plain: "Plain"
        case .bold: "Bold"
        case .rounded: "Rounded"
        case .dashed: "Dashed"
        case .cut: "Cut guide"
        }
    }

    /// The choices offered in a template's style field.
    public static var choiceNames: [String] { allCases.map(\.englishName) }

    public static func named(_ name: String) -> BorderStyle {
        allCases.first { $0.englishName.caseInsensitiveCompare(name) == .orderedSame } ?? .plain
    }
}
