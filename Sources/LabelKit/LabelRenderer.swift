import CoreGraphics
import CoreText
import Foundation
import NiimbotKit

/// How a document should be turned into dots.
public struct RenderOptions: Sendable {
    public var resolution: Resolution
    /// Dither applied to vector content — text, shapes, barcodes.
    ///
    /// Defaults to a hard threshold. Diffusing the anti-aliased edge of a glyph
    /// scatters dots around it, which at 203 dpi reads as dirt rather than as
    /// smoothing.
    public var vectorDitherMode: DitherMode
    public var threshold: Double
    public var fontProvider: any FontProviding
    public var symbolProvider: any SymbolProviding
    /// Draw margin and overflow guides. Preview only; never for printing.
    public var showsGuides: Bool
    /// Shift the whole design down the label, in millimetres.
    ///
    /// Die-cut stock and the printer's gap sensor do not agree perfectly: on
    /// some rolls everything lands a fraction of a millimetre high, leaving a
    /// wider margin at the bottom than the top. This nudges the drawing rather
    /// than touching the firmware's own margin command, whose exact meaning is
    /// not established — see docs/PROTOCOL.md. Negative moves it up.
    public var verticalOffsetMM: Double

    /// Shift the whole design across the label, in millimetres.
    ///
    /// The companion to ``verticalOffsetMM``, measured the same way. Positive
    /// moves the design right.
    public var horizontalOffsetMM: Double

    /// The width of the printer's printable window, in millimetres.
    ///
    /// Label stock is routinely wider than the head that prints on it: NIIMBOT
    /// sells 50 mm labels for a B1 whose head covers 48 mm. Those two millimetres
    /// are not a mistake in the design, they are the part of the paper the
    /// printer physically cannot reach, and refusing to print rather than
    /// accounting for them makes every correctly-sized label unprintable.
    ///
    /// When this is set and narrower than the label, the render is cropped to
    /// the window, centred: the head runs down the middle of the paper path, so
    /// the unreachable strip is split between the two edges.
    ///
    /// Do not read an off-centre print as evidence against this. The first time
    /// this was measured on the verified B1 the frame came out 2 mm in on the
    /// left and flush right, which looked like a right-aligned head; reseating
    /// the roll and printing the same label again centred it. A roll that sits
    /// crooked in the printer produces exactly the same asymmetry as a head
    /// that is offset, and it is by far the more common of the two. Nil renders
    /// the whole label, which is what a preview wants.
    public var printableWidthMM: Double?

    /// Which part of the stock the printhead can reach.
    ///
    /// Published per model by the vendor: most print centred, but nine of their
    /// eighty are flush to the leading edge and seven to the trailing one.
    public var printAlignment: PrintAlignment

    /// Supersampling factor for vector content.
    ///
    /// Rendering large and averaging down gives the threshold a real greyscale
    /// edge to cut, which visibly improves small text. Two is the point of
    /// diminishing returns at these resolutions.
    public var supersample: Int

    public init(
        resolution: Resolution = .dpi203,
        vectorDitherMode: DitherMode = .threshold,
        threshold: Double = 0.5,
        fontProvider: any FontProviding = FontCatalog.shared,
        symbolProvider: any SymbolProviding = EmptySymbolProvider(),
        showsGuides: Bool = false,
        verticalOffsetMM: Double = 0,
        horizontalOffsetMM: Double = 0,
        printableWidthMM: Double? = nil,
        printAlignment: PrintAlignment = .centre,
        supersample: Int = 2
    ) {
        self.horizontalOffsetMM = horizontalOffsetMM
        self.printableWidthMM = printableWidthMM
        self.printAlignment = printAlignment
        self.resolution = resolution
        self.vectorDitherMode = vectorDitherMode
        self.threshold = threshold
        self.fontProvider = fontProvider
        self.symbolProvider = symbolProvider
        self.showsGuides = showsGuides
        self.verticalOffsetMM = verticalOffsetMM
        self.supersample = max(1, min(4, supersample))
    }

    /// Options matching a printer's resolution.
    public static func forModel(_ model: PrinterModelInfo) -> RenderOptions {
        RenderOptions(
            resolution: Resolution(dpi: model.dpi),
            printableWidthMM: model.printableWidthMM,
            printAlignment: model.printAlignment
        )
    }
}

/// Turns a ``LabelDocument`` into the dots a printer burns.
///
/// The renderer is deterministic: the same document and options always give the
/// same bitmap, on every platform. That is what lets the golden-image tests be
/// meaningful, and it is why nothing here consults the current time, the
/// locale, or the display.
public enum LabelRenderer {
    public enum RenderError: Error, Hashable, Sendable {
        case emptyLabel
        case labelTooLarge(dots: Int)
        case contextCreationFailed
    }

    /// The largest page the renderer will build, in dots.
    ///
    /// A continuous-tape design can be arbitrarily long in principle; this
    /// bounds a mistake — a 5 000 mm height from a bad import — before it
    /// allocates a gigabyte.
    public static let maximumDots = 40_000_000

    /// Render one document to a printable bitmap.
    public static func render(
        _ document: LabelDocument,
        options: RenderOptions = RenderOptions()
    ) throws -> MonochromeBitmap {
        let size = document.renderedSize
        let width = options.resolution.wholeDots(size.width)
        let height = options.resolution.wholeDots(size.height)

        guard width > 0, height > 0 else { throw RenderError.emptyLabel }
        guard width * height <= maximumDots else {
            throw RenderError.labelTooLarge(dots: width * height)
        }

        let luminance = try renderLuminance(document, options: options, width: width, height: height)

        var bitmap = Ditherer.dither(
            luminance: luminance,
            width: width,
            height: height,
            mode: options.vectorDitherMode,
            threshold: options.threshold
        )

        if document.isInverted { bitmap = bitmap.inverted() }
        return croppedToPrintableWindow(bitmap, document: document, options: options)
    }

    /// Take the part of the label the printhead can actually reach.
    ///
    /// See ``RenderOptions/printableWidthMM`` and ``RenderOptions/printAlignment``.
    static func croppedToPrintableWindow(
        _ bitmap: MonochromeBitmap,
        document: LabelDocument,
        options: RenderOptions
    ) -> MonochromeBitmap {
        guard let printable = options.printableWidthMM,
              printable > 0,
              printable < document.renderedSize.width
        else { return bitmap }

        let keep = min(bitmap.width, max(1, Int(options.resolution.dots(printable).rounded())))
        let drop = bitmap.width - keep
        guard drop > 0 else { return bitmap }

        // Left-biased when a centred strip is an odd number of dots: a half-dot
        // has to go somewhere, and this keeps the choice deterministic.
        let left = switch options.printAlignment {
        case .leading: 0
        case .centre: drop / 2
        case .trailing: drop
        }
        var cropped = MonochromeBitmap(width: keep, height: bitmap.height)
        for y in 0 ..< bitmap.height {
            for x in 0 ..< keep {
                cropped[x, y] = bitmap[x + left, y]
            }
        }
        return cropped
    }

    /// Render every page of a batch.
    public static func renderPages(
        _ document: LabelDocument,
        options: RenderOptions = RenderOptions(),
        date: Date? = nil,
        locale: Locale = .current
    ) throws -> [MonochromeBitmap] {
        try document.resolvedPages(date: date, locale: locale).map {
            try render($0, options: options)
        }
    }

    /// A greyscale image for on-screen preview, before dithering.
    ///
    /// The editor shows this rather than the dithered result: at screen scale
    /// the dither pattern is misleading, and a teacher judging whether a name
    /// fits wants to see the letterforms, not the halftone.
    public static func renderPreviewImage(
        _ document: LabelDocument,
        options: RenderOptions = RenderOptions(),
        scale: Double = 4
    ) throws -> CGImage {
        let size = document.renderedSize
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard width * height <= maximumDots else {
            throw RenderError.labelTooLarge(dots: width * height)
        }

        let context = try makeContext(width: width, height: height)
        try draw(
            document,
            into: context,
            width: width,
            height: height,
            options: options,
            supersample: 1
        )
        guard let image = context.makeImage() else { throw RenderError.contextCreationFailed }
        return image
    }

    // MARK: - Drawing

    private static func renderLuminance(
        _ document: LabelDocument,
        options: RenderOptions,
        width: Int,
        height: Int
    ) throws -> [Double] {
        let factor = options.supersample
        let sampleWidth = width * factor
        let sampleHeight = height * factor

        let context = try makeContext(width: sampleWidth, height: sampleHeight)
        try draw(
            document,
            into: context,
            width: sampleWidth,
            height: sampleHeight,
            options: options,
            supersample: factor
        )

        guard let data = context.data else { throw RenderError.contextCreationFailed }
        let bytes = data.bindMemory(to: UInt8.self, capacity: sampleWidth * sampleHeight)
        let bytesPerRow = context.bytesPerRow

        var luminance = [Double](repeating: 1, count: width * height)
        let divisor = Double(factor * factor) * 255

        for y in 0 ..< height {
            for x in 0 ..< width {
                var total = 0
                for sy in 0 ..< factor {
                    let row = (y * factor + sy) * bytesPerRow
                    for sx in 0 ..< factor {
                        total += Int(bytes[row + x * factor + sx])
                    }
                }
                luminance[y * width + x] = Double(total) / divisor
            }
        }
        return luminance
    }

    private static func makeContext(width: Int, height: Int) throws -> CGContext {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.linearGray),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.none.rawValue
              )
        else { throw RenderError.contextCreationFailed }

        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setAllowsAntialiasing(true)
        context.setShouldAntialias(true)
        return context
    }

    private static func draw(
        _ document: LabelDocument,
        into context: CGContext,
        width: Int,
        height: Int,
        options: RenderOptions,
        supersample: Int
    ) throws {
        // Millimetres to device pixels, including the supersample factor.
        let scale = Double(width) / max(document.renderedSize.width, 0.0001)

        context.saveGState()
        // Flip so that the label's origin is top-left, as the document model
        // describes it, rather than Core Graphics' bottom-left.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        if options.verticalOffsetMM != 0 || options.horizontalOffsetMM != 0 {
            context.translateBy(
                x: CGFloat(options.horizontalOffsetMM),
                y: CGFloat(options.verticalOffsetMM)
            )
        }

        for element in document.visibleElements {
            context.saveGState()
            applyRotation(element, to: context)
            drawElement(element, document: document, into: context, options: options, scale: scale)
            context.restoreGState()
        }

        if options.showsGuides {
            drawGuides(document, into: context)
        }

        context.restoreGState()
    }

    private static func applyRotation(_ element: LabelElement, to context: CGContext) {
        guard element.rotation != 0 else { return }
        let centre = element.frame.center
        context.translateBy(x: CGFloat(centre.x), y: CGFloat(centre.y))
        context.rotate(by: CGFloat(element.rotation * .pi / 180))
        context.translateBy(x: CGFloat(-centre.x), y: CGFloat(-centre.y))
    }

    private static func rect(_ frame: LabelRect) -> CGRect {
        CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
    }

    private static func drawElement(
        _ element: LabelElement,
        document: LabelDocument,
        into context: CGContext,
        options: RenderOptions,
        scale: Double
    ) {
        let frame = rect(element.frame)

        switch element.content {
        case let .text(text):
            drawText(text, in: frame, context: context, document: document, options: options)
        case let .border(border):
            BorderRenderer.draw(border, in: frame, context: context)
        case let .shape(shape):
            ShapeRenderer.draw(shape, in: frame, context: context)
        case let .line(line):
            ShapeRenderer.drawLine(line, in: frame, context: context)
        case let .barcode(barcode):
            drawBarcode(barcode, in: frame, context: context, document: document, options: options)
        case let .qrCode(qr):
            drawQR(qr, in: frame, context: context)
        case let .symbol(symbol):
            drawSymbol(symbol, in: frame, context: context, options: options)
        case let .image(image):
            drawImage(image, element: element, in: frame, context: context, document: document, scale: scale)
        case let .table(table):
            drawTable(table, in: frame, context: context, document: document, options: options)
        }
    }

    // MARK: - Text

    private static func drawText(
        _ text: TextContent,
        in frame: CGRect,
        context: CGContext,
        document: LabelDocument,
        options: RenderOptions
    ) {
        var string = text.string
        if text.isUppercased { string = string.uppercased() }
        guard !string.isEmpty else { return }

        if text.isInverted {
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(frame)
        }

        // Points are 1/72 inch and millimetres are the document unit; the
        // context is already in millimetres, so a point size converts directly.
        let pointsToMM = 25.4 / 72.0
        let requested = text.fontSize ?? 12
        var sizeInMM = requested * pointsToMM

        if text.autoShrink {
            let fitted = TextLayoutEngine.fittingFontSize(
                string,
                fontProvider: options.fontProvider,
                fontIdentifier: text.fontIdentifier ?? document.defaultFontIdentifier,
                bold: text.isBold,
                italic: text.isItalic,
                into: CGSize(width: frame.width, height: frame.height),
                maximumSize: CGFloat(text.fontSize.map { $0 * pointsToMM } ?? frame.height),
                minimumSize: CGFloat(text.minimumFontSize * pointsToMM),
                lineSpacing: text.lineSpacing,
                letterSpacing: CGFloat(text.letterSpacing),
                wraps: text.wraps
            )
            sizeInMM = Double(fitted)
        }

        let font = options.fontProvider.font(
            identifier: text.fontIdentifier ?? document.defaultFontIdentifier,
            size: CGFloat(sizeInMM),
            bold: text.isBold,
            italic: text.isItalic
        )

        let layout = TextLayoutEngine.layout(
            string,
            font: font,
            maxWidth: text.wraps ? frame.width : .greatestFiniteMagnitude,
            lineSpacing: text.lineSpacing,
            letterSpacing: CGFloat(text.letterSpacing)
        )
        guard !layout.isEmpty else { return }

        context.saveGState()
        context.clip(to: frame)

        if text.textRotation != 0 {
            context.translateBy(x: frame.midX, y: frame.midY)
            context.rotate(by: CGFloat(text.textRotation * .pi / 180))
            context.translateBy(x: -frame.midX, y: -frame.midY)
        }

        context.setFillColor(gray: text.isInverted ? 1 : 0, alpha: 1)
        // The context is flipped, so text drawn straight would come out mirrored;
        // the text matrix flips it back.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)

        let blockTop: CGFloat = switch text.verticalAlignment {
        case .top: frame.minY
        case .middle: frame.minY + (frame.height - layout.height) / 2
        case .bottom: frame.maxY - layout.height
        }

        for (index, line) in layout.lines.enumerated() {
            let baseline = blockTop + layout.firstBaselineOffset
                + CGFloat(index) * layout.lineHeight

            let x: CGFloat = switch text.horizontalAlignment {
            case .leading, .justified: frame.minX
            case .center: frame.minX + (frame.width - line.width) / 2
            case .trailing: frame.maxX - line.width
            }

            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line.line, context)

            if text.isUnderlined {
                let thickness = max(0.15, sizeInMM * 0.06)
                context.fill(
                    CGRect(
                        x: x,
                        y: baseline + line.descent * 0.4,
                        width: line.width,
                        height: thickness
                    )
                )
            }
            if text.isStruckThrough {
                let thickness = max(0.15, sizeInMM * 0.06)
                context.fill(
                    CGRect(
                        x: x,
                        y: baseline - line.ascent * 0.32,
                        width: line.width,
                        height: thickness
                    )
                )
            }
        }

        context.restoreGState()
    }

    // MARK: - Barcodes

    private static func drawBarcode(
        _ barcode: BarcodeContent,
        in frame: CGRect,
        context: CGContext,
        document: LabelDocument,
        options: RenderOptions
    ) {
        guard let pattern = try? BarcodeEncoder.encode(
            barcode.value, symbology: barcode.symbology
        ) else {
            // An invalid value draws nothing rather than drawing something
            // unscannable that looks correct at a glance.
            return
        }

        let modules = barcode.includesQuietZone ? pattern.withQuietZones() : pattern.modules
        guard !modules.isEmpty else { return }

        let moduleWidth = frame.width / CGFloat(modules.count)
        let barHeight = barcode.showsText
            ? frame.height * CGFloat(barcode.barHeightFraction)
            : frame.height

        context.setFillColor(gray: 0, alpha: 1)

        // Bars are emitted as runs so that adjacent dark modules become one
        // rectangle. Drawing them individually leaves hairline seams where
        // rasterisation rounds each edge separately, and those seams are exactly
        // what makes a scanner fail.
        var index = 0
        while index < modules.count {
            guard modules[index] else { index += 1; continue }
            var run = 1
            while index + run < modules.count, modules[index + run] { run += 1 }
            context.fill(
                CGRect(
                    x: frame.minX + CGFloat(index) * moduleWidth,
                    y: frame.minY,
                    width: moduleWidth * CGFloat(run),
                    height: barHeight
                )
            )
            index += run
        }

        guard barcode.showsText else { return }
        let textFrame = CGRect(
            x: frame.minX,
            y: frame.minY + barHeight,
            width: frame.width,
            height: frame.height - barHeight
        )
        var caption = TextContent(
            string: pattern.humanReadable,
            fontSize: barcode.textFontSize,
            horizontalAlignment: .center,
            verticalAlignment: .middle,
            autoShrink: true,
            minimumFontSize: 4,
            wraps: false
        )
        caption.fontIdentifier = "jetbrains-mono"
        drawText(caption, in: textFrame, context: context, document: document, options: options)
    }

    private static func drawQR(_ qr: QRContent, in frame: CGRect, context: CGContext) {
        guard let matrix = try? QRCodeGenerator.generate(
            qr.value, correctionLevel: qr.correctionLevel
        ) else { return }

        let padded = matrix.withQuietZone(qr.quietZoneModules)
        // Square, centred: a stretched QR code does not scan.
        let side = min(frame.width, frame.height)
        let moduleSize = side / CGFloat(padded.size)
        let originX = frame.minX + (frame.width - moduleSize * CGFloat(padded.size)) / 2
        let originY = frame.minY + (frame.height - moduleSize * CGFloat(padded.size)) / 2

        context.setFillColor(gray: 0, alpha: 1)
        for y in 0 ..< padded.size {
            var x = 0
            while x < padded.size {
                guard padded[x, y] else { x += 1; continue }
                var run = 1
                while x + run < padded.size, padded[x + run, y] { run += 1 }
                context.fill(
                    CGRect(
                        x: originX + CGFloat(x) * moduleSize,
                        y: originY + CGFloat(y) * moduleSize,
                        width: moduleSize * CGFloat(run),
                        height: moduleSize
                    )
                )
                x += run
            }
        }
    }

    // MARK: - Symbols and images

    private static func drawSymbol(
        _ symbol: SymbolContent,
        in frame: CGRect,
        context: CGContext,
        options: RenderOptions
    ) {
        guard let vector = options.symbolProvider.path(for: symbol.identifier) else { return }
        let path = vector.cgPath(
            fitting: frame,
            preservingAspectRatio: symbol.preservesAspectRatio
        )

        context.saveGState()
        context.addPath(path)
        if symbol.isFilled {
            context.setFillColor(gray: 0, alpha: 1)
            if vector.fillRule == .evenOdd {
                context.fillPath(using: .evenOdd)
            } else {
                context.fillPath()
            }
        } else {
            context.setStrokeColor(gray: 0, alpha: 1)
            context.setLineWidth(CGFloat(symbol.strokeWidth))
            context.setLineJoin(.round)
            context.setLineCap(.round)
            context.strokePath()
        }
        context.restoreGState()
    }

    private static func drawImage(
        _ image: ImageContent,
        element: LabelElement,
        in frame: CGRect,
        context: CGContext,
        document: LabelDocument,
        scale: Double
    ) {
        guard let data = document.assets[image.assetIdentifier],
              let source = ImageLoader.loadGrayscale(data)
        else { return }

        // Resample to the exact dot count the frame occupies, then dither there.
        // Dithering before scaling would resample the dot pattern itself, which
        // turns a clean halftone into moiré.
        let targetWidth = max(1, Int((frame.width * scale).rounded()))
        let targetHeight = max(1, Int((frame.height * scale).rounded()))

        var (samples, width, height) = ImageLoader.resample(
            source,
            to: (targetWidth, targetHeight),
            preservingAspectRatio: image.preservesAspectRatio
        )

        samples = Ditherer.adjust(
            samples,
            brightness: image.brightness,
            contrast: image.contrast,
            invert: image.isInverted
        )
        if image.removesBackground {
            samples = Ditherer.removeBackground(samples)
        }

        let dithered = Ditherer.dither(
            luminance: samples,
            width: width,
            height: height,
            mode: image.ditherMode,
            threshold: image.threshold
        )

        guard let cgImage = ImageLoader.makeImage(from: dithered) else { return }

        let drawnWidth = CGFloat(width) / CGFloat(scale)
        let drawnHeight = CGFloat(height) / CGFloat(scale)
        let target = CGRect(
            x: frame.minX + (frame.width - drawnWidth) / 2,
            y: frame.minY + (frame.height - drawnHeight) / 2,
            width: drawnWidth,
            height: drawnHeight
        )

        context.saveGState()
        // The image is already one bit; smoothing it would reintroduce greys
        // that the final threshold then has to guess at.
        context.interpolationQuality = .none
        context.setShouldAntialias(false)
        // The context is flipped, so the image needs flipping back.
        context.translateBy(x: 0, y: target.midY * 2)
        context.scaleBy(x: 1, y: -1)
        context.draw(cgImage, in: target)
        context.restoreGState()
    }

    // MARK: - Tables

    private static func drawTable(
        _ table: TableContent,
        in frame: CGRect,
        context: CGContext,
        document: LabelDocument,
        options: RenderOptions
    ) {
        let columnWidth = frame.width / CGFloat(table.columns)
        let rowHeight = frame.height / CGFloat(table.rows)

        if table.stroke.width > 0 {
            context.saveGState()
            context.setStrokeColor(gray: 0, alpha: 1)
            context.setLineWidth(CGFloat(table.stroke.width))
            for column in 0 ... table.columns {
                let x = frame.minX + CGFloat(column) * columnWidth
                context.move(to: CGPoint(x: x, y: frame.minY))
                context.addLine(to: CGPoint(x: x, y: frame.maxY))
            }
            for row in 0 ... table.rows {
                let y = frame.minY + CGFloat(row) * rowHeight
                context.move(to: CGPoint(x: frame.minX, y: y))
                context.addLine(to: CGPoint(x: frame.maxX, y: y))
            }
            context.strokePath()
            context.restoreGState()
        }

        guard !table.cells.isEmpty else { return }
        for row in 0 ..< table.rows {
            for column in 0 ..< table.columns {
                let value = table.cell(row: row, column: column)
                guard !value.isEmpty else { continue }
                let cellFrame = CGRect(
                    x: frame.minX + CGFloat(column) * columnWidth,
                    y: frame.minY + CGFloat(row) * rowHeight,
                    width: columnWidth,
                    height: rowHeight
                ).insetBy(dx: 0.4, dy: 0.2)

                let content = TextContent(
                    string: value,
                    fontSize: table.fontSize,
                    isBold: table.hasHeaderRow && row == 0,
                    horizontalAlignment: .center,
                    verticalAlignment: .middle,
                    autoShrink: true,
                    minimumFontSize: 4,
                    wraps: true
                )
                drawText(content, in: cellFrame, context: context, document: document, options: options)
            }
        }
    }

    // MARK: - Guides

    private static func drawGuides(_ document: LabelDocument, into context: CGContext) {
        context.saveGState()
        context.setStrokeColor(gray: 0.6, alpha: 1)
        context.setLineWidth(0.15)
        context.setLineDash(phase: 0, lengths: [0.8, 0.8])
        context.stroke(rect(document.contentBounds))

        context.setStrokeColor(gray: 0.35, alpha: 1)
        context.setLineDash(phase: 0, lengths: [0.4, 0.4])
        for element in document.overflowingElements() {
            context.stroke(rect(element.frame))
        }
        context.restoreGState()
    }
}
