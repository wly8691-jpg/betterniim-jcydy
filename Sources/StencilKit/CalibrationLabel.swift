import Foundation
import LabelKit

/// The alignment label.
///
/// Die-cut stock and the printer's gap sensor never agree perfectly. On the B1
/// this project verified against, with 50 × 30 mm stock, the design landed
/// about 0.3 mm high: the very top of a full-bleed frame fell on the backing and
/// the bottom of the label had a matching sliver of spare white. It is small,
/// but on a name badge it is the difference between looking made and looking
/// printed.
///
/// This label measures it. It draws a frame exactly on the label edge and a
/// millimetre scale down both sides; whatever is missing from the top is the
/// offset to dial in. Lives here rather than in the command-line tool so the app
/// and the harness measure with the same ruler.
public enum CalibrationLabel {
    /// Build an alignment label for a given stock size.
    public static func makeDocument(size: LabelSize) -> LabelDocument {
        var document = LabelDocument(
            name: String(localized: "Alignment", bundle: .module),
            size: size,
            margins: .zero
        )

        // The frame sits on the label edge, so any part of it that is missing
        // has fallen off that end.
        document.add(
            LabelElement(
                frame: LabelRect(
                    x: 0.2, y: 0.2, width: size.width - 0.4, height: size.height - 0.4
                ),
                content: .shape(
                    ShapeContent(kind: .rectangle, fill: .none, stroke: StrokeStyle(width: 0.4))
                )
            )
        )

        // A rule across the middle: a shift shows as an asymmetry either side.
        document.add(
            LabelElement(
                frame: LabelRect(
                    x: 2, y: size.height / 2, width: size.width - 4, height: 0.1
                ),
                content: .line(LineContent(stroke: StrokeStyle(width: 0.3)))
            )
        )

        // Stops short of the trailing edge: a tick placed exactly at the label
        // height would extend a fraction past it and read as an overflow.
        var offset = 0.0
        while offset <= size.height - 0.2 {
            // Numbered every 2 mm near the leading edge, where the measurement
            // is taken, and every 5 mm below. One-millimetre numbering collides
            // with itself at this size and makes the scale unreadable.
            let isNumbered = offset < 12.5
                ? offset.truncatingRemainder(dividingBy: 2) < 0.01
                : offset.truncatingRemainder(dividingBy: 5) < 0.01
            let length = isNumbered ? 3.0 : 1.5

            for x in [0.6, size.width - 0.6 - length] {
                document.add(
                    LabelElement(
                        frame: LabelRect(x: x, y: offset, width: length, height: 0.1),
                        content: .line(LineContent(stroke: StrokeStyle(width: 0.25)))
                    )
                )
            }

            if isNumbered, offset > 0.5, offset < size.height - 0.5 {
                document.add(
                    LabelElement(
                        frame: LabelRect(x: 4.2, y: offset - 0.9, width: 8, height: 1.8),
                        content: .text(
                            TextContent(
                                string: "\(Int(offset))",
                                fontSize: 7,
                                horizontalAlignment: .leading,
                                autoShrink: true,
                                minimumFontSize: 4,
                                wraps: false
                            )
                        )
                    )
                )
            }
            offset += 1
        }

        document.add(
            LabelElement(
                frame: LabelRect(
                    x: size.width * 0.3,
                    y: size.height / 2 - 3.2,
                    width: size.width * 0.55,
                    height: 3
                ),
                content: .text(
                    TextContent(
                        // Uppercased here rather than kept as a second string: one
                                // word, one translation, and no two keys
                                // that differ only in case.
                                string: String(localized: "Alignment", bundle: .module)
                                    .uppercased(with: .current),
                        fontSize: 7,
                        isBold: true,
                        horizontalAlignment: .trailing,
                        autoShrink: true,
                        minimumFontSize: 4,
                        wraps: false
                    )
                )
            )
        )

        return document
    }

    /// The largest offset the setting allows, in millimetres.
    ///
    /// Anything beyond this is not a stock tolerance; it means the printer's own
    /// gap calibration needs running, and papering over it with an offset would
    /// hide a real problem.
    public static let maximumOffsetMM = 5.0
}
