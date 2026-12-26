import CoreGraphics
import CoreText
import Foundation

/// One laid-out line of text.
public struct LaidOutLine {
    public let line: CTLine
    /// Typographic width in points.
    public let width: CGFloat
    public let ascent: CGFloat
    public let descent: CGFloat
    public let leading: CGFloat
    /// Range of the source string this line covers.
    public let range: CFRange
}

/// A block of text measured and broken into lines.
public struct TextLayout {
    public let lines: [LaidOutLine]
    /// Widest line, in points.
    public let width: CGFloat
    /// Total height including line spacing, in points.
    public let height: CGFloat
    /// Distance from the top of the block to the first baseline.
    public let firstBaselineOffset: CGFloat
    /// Baseline-to-baseline distance.
    public let lineHeight: CGFloat
    /// Width of the widest single word, which is the narrowest the block can be
    /// laid out without breaking a word in half.
    public let longestWordWidth: CGFloat

    public var isEmpty: Bool { lines.isEmpty }
}

/// Breaks text into lines and measures it.
///
/// Deliberately manual rather than handed to `CTFrame`: the renderer needs a
/// height before it has a frame, in order to shrink text to fit, and it needs
/// per-line control for letter spacing and for the vertical alignment modes a
/// frame does not offer.
public enum TextLayoutEngine {
    static let fontAttribute = NSAttributedString.Key(kCTFontAttributeName as String)
    static let ligatureAttribute = NSAttributedString.Key(kCTLigatureAttributeName as String)
    static let kernAttribute = NSAttributedString.Key(kCTKernAttributeName as String)
    /// Tells Core Text to paint glyphs in the context's fill colour.
    ///
    /// Without this, `CTLineDraw` paints black regardless of what the context
    /// is set to, so every reversed heading in the template library came out
    /// black on black — a solid bar where the words should be.
    static let colourFromContextAttribute = NSAttributedString.Key(
        kCTForegroundColorFromContextAttributeName as String
    )

    /// Lay `string` out at `font`, wrapping at `maxWidth` points.
    ///
    /// - Parameter maxWidth: pass `.greatestFiniteMagnitude` not to wrap.
    public static func layout(
        _ string: String,
        font: CTFont,
        maxWidth: CGFloat,
        lineSpacing: Double = 1.0,
        letterSpacing: CGFloat = 0
    ) -> TextLayout {
        guard !string.isEmpty else {
            return TextLayout(
                lines: [], width: 0, height: 0, firstBaselineOffset: 0, lineHeight: 0,
                longestWordWidth: 0
            )
        }

        // Core Text's own attribute keys rather than the AppKit/UIKit aliases,
        // so this file compiles against Foundation alone and behaves identically
        // on every platform.
        var attributes: [NSAttributedString.Key: Any] = [
            fontAttribute: font,
            // Ligatures off: on a label a "fi" ligature is a liability, and at
            // 203 dpi it just prints as a blot.
            ligatureAttribute: 0,
            colourFromContextAttribute: true,
        ]
        if letterSpacing != 0 {
            attributes[kernAttribute] = letterSpacing
        }

        var laidOut: [LaidOutLine] = []
        var longestWord: CGFloat = 0

        // Hard line breaks are honoured first, then each paragraph is wrapped.
        for paragraph in string.components(separatedBy: .newlines) {
            guard !paragraph.isEmpty else {
                laidOut.append(makeEmptyLine(font: font))
                continue
            }

            // Measure the widest word, so a caller can refuse a size at which a
            // word would have to be broken across lines.
            for word in paragraph.split(whereSeparator: { $0.isWhitespace }) {
                let measured = CTLineCreateWithAttributedString(
                    NSAttributedString(string: String(word), attributes: attributes)
                )
                longestWord = max(longestWord, CGFloat(CTLineGetTypographicBounds(measured, nil, nil, nil)))
            }

            let attributed = NSAttributedString(string: paragraph, attributes: attributes)
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            let length = attributed.length
            var start = 0

            while start < length {
                let count = maxWidth.isFinite && maxWidth > 0
                    ? CTTypesetterSuggestLineBreak(typesetter, start, Double(maxWidth))
                    : length - start
                let take = max(1, count)
                let range = CFRange(location: start, length: take)
                let line = CTTypesetterCreateLine(typesetter, range)

                var ascent: CGFloat = 0
                var descent: CGFloat = 0
                var leading: CGFloat = 0
                let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

                laidOut.append(
                    LaidOutLine(
                        line: line,
                        width: width,
                        ascent: ascent,
                        descent: descent,
                        leading: leading,
                        range: range
                    )
                )
                start += take
            }
        }

        let ascent = laidOut.map(\.ascent).max() ?? CTFontGetAscent(font)
        let descent = laidOut.map(\.descent).max() ?? CTFontGetDescent(font)
        let leading = laidOut.map(\.leading).max() ?? CTFontGetLeading(font)
        let naturalLineHeight = ascent + descent + leading
        let lineHeight = naturalLineHeight * CGFloat(lineSpacing)

        // The block's height is the space the glyphs occupy: the extra leading
        // below the last line would push a vertically centred label off centre.
        let height = laidOut.isEmpty
            ? 0
            : lineHeight * CGFloat(laidOut.count - 1) + ascent + descent

        return TextLayout(
            lines: laidOut,
            width: laidOut.map(\.width).max() ?? 0,
            height: height,
            firstBaselineOffset: ascent,
            lineHeight: lineHeight,
            longestWordWidth: longestWord
        )
    }

    /// The largest size at or below `maximumSize` whose layout fits `size`.
    ///
    /// Binary search rather than stepping down by a point: a 60 pt heading that
    /// needs to become 9 pt would otherwise cost fifty layout passes, and this
    /// runs on every keystroke in the editor.
    public static func fittingFontSize(
        _ string: String,
        fontProvider: any FontProviding,
        fontIdentifier: String?,
        bold: Bool,
        italic: Bool,
        into size: CGSize,
        maximumSize: CGFloat,
        minimumSize: CGFloat,
        lineSpacing: Double,
        letterSpacing: CGFloat,
        wraps: Bool
    ) -> CGFloat {
        guard !string.isEmpty, size.width > 0, size.height > 0 else { return maximumSize }

        func fits(_ candidate: CGFloat) -> Bool {
            let font = fontProvider.font(
                identifier: fontIdentifier, size: candidate, bold: bold, italic: italic
            )
            let layout = layout(
                string,
                font: font,
                maxWidth: wraps ? size.width : .greatestFiniteMagnitude,
                lineSpacing: lineSpacing,
                letterSpacing: letterSpacing * candidate / 10
            )
            // The width test has to be exact. Drawing lays the text out against
            // the frame width itself, so any slack here lets the search settle
            // just over the wrap threshold — the fitted size then wraps when it
            // is finally drawn, which is how "FICTION" became "FICTIO / N".
            // Height may overflow by a hair; the frame is not clipped that tightly.
            return layout.width <= size.width
                && layout.longestWordWidth <= size.width
                && layout.height <= size.height + 0.5
        }

        if fits(maximumSize) { return maximumSize }

        var low = minimumSize
        var high = maximumSize
        // A quarter point is finer than one dot at 300 dpi, so further precision
        // could not change the printed result.
        while high - low > 0.25 {
            let mid = (low + high) / 2
            if fits(mid) { low = mid } else { high = mid }
        }
        return max(minimumSize, low)
    }

    private static func makeEmptyLine(font: CTFont) -> LaidOutLine {
        let attributed = NSAttributedString(string: " ", attributes: [fontAttribute: font])
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        _ = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        return LaidOutLine(
            line: line,
            width: 0,
            ascent: ascent,
            descent: descent,
            leading: leading,
            range: CFRange(location: 0, length: 0)
        )
    }
}
