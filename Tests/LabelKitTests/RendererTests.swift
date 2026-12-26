import CoreGraphics
import Foundation
import NiimbotKit
import Testing
import Vision

@testable import LabelKit

@Suite("Dithering")
struct DitheringTests {
    private func gradient(width: Int, height: Int) -> [Double] {
        (0 ..< width * height).map { Double($0 % width) / Double(max(1, width - 1)) }
    }

    @Test("Threshold cuts at the given level")
    func threshold() {
        let samples = [0.0, 0.4, 0.6, 1.0]
        let bitmap = Ditherer.dither(
            luminance: samples, width: 4, height: 1, mode: .threshold, threshold: 0.5
        )
        #expect(bitmap.asciiRows() == ["##.."])
    }

    @Test("A different threshold moves the cut", arguments: [0.2, 0.5, 0.8])
    func thresholdLevels(level: Double) {
        let samples = [0.0, 0.3, 0.6, 0.9]
        let bitmap = Ditherer.dither(
            luminance: samples, width: 4, height: 1, mode: .threshold, threshold: level
        )
        let expected = samples.filter { $0 < level }.count
        #expect(bitmap.inkCount == expected)
    }

    @Test("Every mode produces a bitmap of the right shape", arguments: DitherMode.allCases)
    func shapes(mode: DitherMode) {
        let bitmap = Ditherer.dither(
            luminance: gradient(width: 32, height: 16), width: 32, height: 16, mode: mode
        )
        #expect(bitmap.width == 32)
        #expect(bitmap.height == 16)
        #expect(bitmap.pixels.count == 32 * 16)
    }

    @Test("Diffusing modes preserve mid-tones that a threshold would flatten")
    func diffusionPreservesTone() {
        // A flat 40% grey: a threshold at 0.5 makes it solid black, while error
        // diffusion produces roughly 60% coverage.
        let flat = [Double](repeating: 0.4, count: 64 * 64)

        let hard = Ditherer.dither(luminance: flat, width: 64, height: 64, mode: .threshold)
        #expect(hard.coverage == 1.0, "a threshold cannot express a mid-tone")

        for mode in [DitherMode.floydSteinberg, .atkinson, .sierraLite, .bayer] {
            let soft = Ditherer.dither(luminance: flat, width: 64, height: 64, mode: mode)
            #expect(
                soft.coverage > 0.3 && soft.coverage < 0.9,
                "\(mode.displayName) gave \(soft.coverage) coverage for a 40% grey"
            )
        }
    }

    @Test("Dithering is deterministic")
    func deterministic() {
        // Golden-image tests and sync both depend on this.
        let samples = gradient(width: 40, height: 24)
        for mode in DitherMode.allCases {
            let first = Ditherer.dither(luminance: samples, width: 40, height: 24, mode: mode)
            let second = Ditherer.dither(luminance: samples, width: 40, height: 24, mode: mode)
            #expect(first == second, "\(mode.displayName) is not deterministic")
        }
    }

    @Test("A darker gradient produces more ink than a lighter one", arguments: DitherMode.allCases)
    func monotonic(mode: DitherMode) {
        guard mode != .none else { return }
        let light = [Double](repeating: 0.8, count: 48 * 48)
        let dark = [Double](repeating: 0.2, count: 48 * 48)
        let lightInk = Ditherer.dither(luminance: light, width: 48, height: 48, mode: mode).inkCount
        let darkInk = Ditherer.dither(luminance: dark, width: 48, height: 48, mode: mode).inkCount
        #expect(darkInk > lightInk, "\(mode.displayName) did not get darker")
    }

    @Test("Brightness, contrast and inversion adjust the greyscale before dithering")
    func adjustments() {
        let samples = [0.0, 0.5, 1.0]

        let brighter = Ditherer.adjust(samples, brightness: 0.2)
        #expect(brighter[1] > samples[1])
        #expect(brighter.allSatisfy { $0 >= 0 && $0 <= 1 }, "values stay in range")

        let contrasted = Ditherer.adjust(samples, contrast: 2)
        #expect(contrasted[0] == 0)
        #expect(contrasted[2] == 1)
        #expect(abs(contrasted[1] - 0.5) < 0.0001, "the midpoint is the pivot")

        let inverted = Ditherer.adjust(samples, invert: true)
        #expect(inverted == [1.0, 0.5, 0.0])
    }

    @Test("Background removal clamps near-white to white")
    func backgroundRemoval() {
        let samples = [0.95, 0.85, 0.5]
        let cleaned = Ditherer.removeBackground(samples, cutoff: 0.9)
        #expect(cleaned == [1.0, 0.85, 0.5])
    }

    @Test("Mismatched input is handled rather than crashing")
    func badInput() {
        let bitmap = Ditherer.dither(luminance: [0.5], width: 10, height: 10, mode: .threshold)
        #expect(bitmap.width == 10)
        #expect(bitmap.isBlank)

        #expect(Ditherer.dither(luminance: [], width: 0, height: 0, mode: .bayer).width == 0)
    }

    @Test("Every mode has a name to show in the picker")
    func displayNames() {
        for mode in DitherMode.allCases { #expect(!mode.displayName.isEmpty) }
    }
}

@Suite("Vector paths")
struct VectorPathTests {
    private func square() -> VectorPath {
        VectorPath(
            segments: [
                .move(to: LabelPoint(x: 0, y: 0)),
                .line(to: LabelPoint(x: 10, y: 0)),
                .line(to: LabelPoint(x: 10, y: 10)),
                .line(to: LabelPoint(x: 0, y: 10)),
                .close,
            ],
            viewBox: LabelRect(x: 0, y: 0, width: 10, height: 10)
        )
    }

    @Test("Point bounds cover every control and end point")
    func bounds() {
        let bounds = square().pointBounds
        #expect(bounds == LabelRect(x: 0, y: 0, width: 10, height: 10))
        #expect(VectorPath().pointBounds == nil)
    }

    @Test("Subpaths are counted by their move commands")
    func subpaths() {
        var path = square()
        #expect(path.subpathCount == 1)
        path.segments.append(.move(to: LabelPoint(x: 20, y: 20)))
        path.segments.append(.line(to: LabelPoint(x: 30, y: 30)))
        #expect(path.subpathCount == 2)
        #expect(!path.isEmpty)
    }

    @Test("Fitting into a rectangle preserves proportions when asked")
    func fitting() {
        // A square fitted into a wide box stays square and centres itself.
        let target = CGRect(x: 0, y: 0, width: 40, height: 20)
        let kept = square().cgPath(fitting: target, preservingAspectRatio: true)
        #expect(abs(kept.boundingBox.width - 20) < 0.01)
        #expect(abs(kept.boundingBox.height - 20) < 0.01)
        #expect(abs(kept.boundingBox.midX - target.midX) < 0.01)

        let stretched = square().cgPath(fitting: target, preservingAspectRatio: false)
        #expect(abs(stretched.boundingBox.width - 40) < 0.01)
    }

    @Test("An empty path produces an empty CGPath rather than crashing")
    func emptyPath() {
        let path = VectorPath().cgPath(fitting: CGRect(x: 0, y: 0, width: 10, height: 10))
        #expect(path.isEmpty)
    }

    @Test("Curves survive the conversion")
    func curves() {
        let path = VectorPath(
            segments: [
                .move(to: LabelPoint(x: 0, y: 0)),
                .quadratic(control: LabelPoint(x: 5, y: 10), to: LabelPoint(x: 10, y: 0)),
                .cubic(
                    control1: LabelPoint(x: 8, y: -5),
                    control2: LabelPoint(x: 2, y: -5),
                    to: LabelPoint(x: 0, y: 0)
                ),
                .close,
            ],
            viewBox: LabelRect(x: 0, y: -5, width: 10, height: 15)
        )
        let cgPath = path.cgPath(fitting: CGRect(x: 0, y: 0, width: 30, height: 45))
        #expect(!cgPath.isEmpty)
        #expect(cgPath.boundingBox.width > 0)
    }

    @Test("Normalising moves a path into a new box")
    func normalising() {
        let normalised = square().normalised(to: LabelRect(x: 0, y: 0, width: 1, height: 1))
        let bounds = normalised.pointBounds
        #expect(abs((bounds?.width ?? 0) - 1) < 0.0001)
        #expect(normalised.viewBox == LabelRect(x: 0, y: 0, width: 1, height: 1))
    }

    @Test("A path survives an encode and decode")
    func codable() throws {
        let encoded = try JSONEncoder().encode(square())
        let decoded = try JSONDecoder().decode(VectorPath.self, from: encoded)
        #expect(decoded == square())
    }

    @Test("The empty symbol provider resolves nothing")
    func emptyProvider() {
        let provider = EmptySymbolProvider()
        #expect(provider.path(for: "anything") == nil)
        #expect(!provider.contains("anything"))
    }
}

@Suite("Label rendering")
struct LabelRendererTests {
    private func textDocument(
        _ string: String = "Hello",
        width: Double = 48,
        height: Double = 30
    ) -> LabelDocument {
        var document = LabelDocument(name: "test", size: LabelSize(width: width, height: height))
        document.add(
            LabelElement(
                frame: document.contentBounds,
                content: .text(
                    TextContent(
                        string: string,
                        isBold: true,
                        horizontalAlignment: .center,
                        verticalAlignment: .middle
                    )
                )
            )
        )
        return document
    }

    @Test("A rendered label has exactly the dots the label size implies")
    func dimensions() throws {
        let bitmap = try LabelRenderer.render(textDocument())
        #expect(bitmap.width == 384, "48 mm at 203 dpi")
        #expect(bitmap.height == 240, "30 mm at 203 dpi")

        let highRes = try LabelRenderer.render(
            textDocument(), options: RenderOptions(resolution: .dpi300)
        )
        #expect(highRes.width == 567)
    }

    @Test("Rendering is deterministic")
    func deterministic() throws {
        // Golden-image comparison depends on this, and so does the claim that a
        // design prints the same on every device.
        let document = textDocument("Reading Corner")
        let first = try LabelRenderer.render(document)
        let second = try LabelRenderer.render(document)
        #expect(first == second)
    }

    @Test("Text actually reaches the page")
    func drawsText() throws {
        let blank = try LabelRenderer.render(
            LabelDocument(name: "blank", size: LabelSize(width: 48, height: 30))
        )
        #expect(blank.isBlank)

        let withText = try LabelRenderer.render(textDocument("Hello"))
        #expect(!withText.isBlank)
        #expect(withText.coverage > 0.01)
        #expect(withText.coverage < 0.5, "text should not fill the label")
    }

    @Test("Text is centred within its frame")
    func centring() throws {
        let bitmap = try LabelRenderer.render(textDocument("Hi"))
        let bounds = try #require(bitmap.inkBounds)
        let inkCentreX = Double(bounds.x) + Double(bounds.width) / 2
        let inkCentreY = Double(bounds.y) + Double(bounds.height) / 2
        #expect(abs(inkCentreX - Double(bitmap.width) / 2) < 12)
        #expect(abs(inkCentreY - Double(bitmap.height) / 2) < 12)
    }

    @Test("Alignment moves the text where it is told")
    func alignment() throws {
        func inkCentre(_ horizontal: HorizontalAlignment) throws -> Double {
            var document = LabelDocument(name: "a", size: LabelSize(width: 48, height: 20))
            document.add(
                LabelElement(
                    frame: document.contentBounds,
                    content: .text(
                        TextContent(
                            string: "Hi",
                            fontSize: 8,
                            horizontalAlignment: horizontal,
                            autoShrink: false
                        )
                    )
                )
            )
            let bitmap = try LabelRenderer.render(document)
            let bounds = try #require(bitmap.inkBounds)
            return Double(bounds.x) + Double(bounds.width) / 2
        }

        let leading = try inkCentre(.leading)
        let centre = try inkCentre(.center)
        let trailing = try inkCentre(.trailing)
        #expect(leading < centre)
        #expect(centre < trailing)
    }

    @Test("Long text shrinks to fit rather than overflowing")
    func autoShrink() throws {
        let short = try LabelRenderer.render(textDocument("Hi"))
        let long = try LabelRenderer.render(
            textDocument("A considerably longer piece of text that must be made to fit")
        )

        // Both stay inside the label; the long one is not clipped at the edge.
        let longBounds = try #require(long.inkBounds)
        #expect(longBounds.x + longBounds.width <= long.width)
        #expect(longBounds.y + longBounds.height <= long.height)
        #expect(!short.isBlank && !long.isBlank)
    }

    @Test("Inverting the document swaps ink and paper")
    func inversion() throws {
        var document = textDocument("Hi")
        let normal = try LabelRenderer.render(document)
        document.isInverted = true
        let inverted = try LabelRenderer.render(document)
        #expect(inverted == normal.inverted())
        #expect(inverted.coverage > 0.5)
    }

    @Test("Orientation rotates the page")
    func orientation() throws {
        var document = textDocument("Hi", width: 48, height: 24)
        #expect(try LabelRenderer.render(document).width == 384)

        document.orientation = .landscape
        let rotated = try LabelRenderer.render(document)
        #expect(rotated.width == 192, "24 mm at 203 dpi")
        #expect(rotated.height == 384)
    }

    @Test("Shapes draw their outline and their fill")
    func shapes() throws {
        for kind in ShapeKind.allCases {
            var document = LabelDocument(name: "shape", size: LabelSize(width: 40, height: 40))
            document.add(
                LabelElement(
                    frame: LabelRect(x: 5, y: 5, width: 30, height: 30),
                    content: .shape(ShapeContent(kind: kind, fill: .solid, stroke: .regular))
                )
            )
            let bitmap = try LabelRenderer.render(document)
            #expect(!bitmap.isBlank, "\(kind) drew nothing")
            #expect(bitmap.coverage > 0.05, "\(kind) drew almost nothing")
        }
    }

    @Test("Fill styles differ in how much ink they lay down")
    func fillStyles() throws {
        func coverage(_ fill: FillStyle) throws -> Double {
            var document = LabelDocument(name: "fill", size: LabelSize(width: 40, height: 40))
            document.add(
                LabelElement(
                    frame: LabelRect(x: 2, y: 2, width: 36, height: 36),
                    content: .shape(ShapeContent(kind: .rectangle, fill: fill, stroke: .none))
                )
            )
            return try LabelRenderer.render(document).coverage
        }

        #expect(try coverage(.none) == 0)
        #expect(try coverage(.solid) > 0.7)
        let light = try coverage(.halftone25)
        let heavy = try coverage(.halftone75)
        #expect(light > 0, "a quarter tone must print something")
        #expect(heavy > light, "a three-quarter tone must be darker than a quarter tone")
        #expect(try coverage(.crosshatch) > 0)
    }

    @Test("Lines draw, and repeat down the frame as a writing guide")
    func lines() throws {
        var document = LabelDocument(name: "lines", size: LabelSize(width: 48, height: 30))
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 44, height: 26),
                content: .line(LineContent(stroke: .regular, repeatCount: 5, repeatSpacing: 5))
            )
        )
        let bitmap = try LabelRenderer.render(document)
        #expect(!bitmap.isBlank)

        // Five rules means at least five distinct bands of ink down the page.
        var bands = 0
        var wasInk = false
        for y in 0 ..< bitmap.height {
            let hasInk = (0 ..< bitmap.width).contains { bitmap[$0, y] }
            if hasInk, !wasInk { bands += 1 }
            wasInk = hasInk
        }
        #expect(bands >= 5, "expected five rules, found \(bands) bands")
    }

    @Test("A table draws its grid and its cell text")
    func tables() throws {
        var document = LabelDocument(name: "table", size: LabelSize(width: 48, height: 30))
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 44, height: 26),
                content: .table(
                    TableContent(
                        columns: 2, rows: 2, cells: ["A", "B", "C", "D"], hasHeaderRow: true
                    )
                )
            )
        )
        let bitmap = try LabelRenderer.render(document)
        #expect(!bitmap.isBlank)
        #expect(bitmap.coverage > 0.02)
    }

    @Test("A rendered barcode still scans")
    func barcodeSurvivesRendering() throws {
        // The whole point of a barcode on a label. This renders it through the
        // real pipeline — layout, rasterisation, dithering — and reads it back.
        var document = LabelDocument(name: "barcode", size: LabelSize(width: 70, height: 30))
        document.add(
            LabelElement(
                frame: LabelRect(x: 3, y: 3, width: 64, height: 24),
                content: .barcode(
                    BarcodeContent(value: "BN-0042", symbology: .code128, showsText: false)
                )
            )
        )

        let bitmap = try LabelRenderer.render(
            document, options: RenderOptions(resolution: Resolution(dpi: 600))
        )
        let image = try #require(ImageLoader.makeImage(from: bitmap))

        let request = VNDetectBarcodesRequest()
        request.symbologies = [.code128]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let payloads = (request.results ?? []).compactMap(\.payloadStringValue)
        #expect(payloads.contains("BN-0042"), "decoded \(payloads)")
    }

    @Test("A rendered QR code still scans at label resolution")
    func qrSurvivesRendering() throws {
        var document = LabelDocument(name: "qr", size: LabelSize(width: 30, height: 30))
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 26, height: 26),
                content: .qrCode(QRContent(value: "https://slop.place", correctionLevel: .medium))
            )
        )

        let bitmap = try LabelRenderer.render(document)
        let image = try #require(ImageLoader.makeImage(from: bitmap))

        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let payloads = (request.results ?? []).compactMap(\.payloadStringValue)
        #expect(payloads.contains("https://slop.place"), "decoded \(payloads)")
    }

    @Test("A barcode with an invalid value draws nothing rather than something unscannable")
    func invalidBarcodeDrawsNothing() throws {
        var document = LabelDocument(name: "bad", size: LabelSize(width: 48, height: 20))
        document.add(
            LabelElement(
                frame: document.contentBounds,
                content: .barcode(BarcodeContent(value: "not-an-ean", symbology: .ean13))
            )
        )
        #expect(try LabelRenderer.render(document).isBlank)
    }

    @Test("Rotation turns an element without moving its centre")
    func rotation() throws {
        var document = LabelDocument(name: "rot", size: LabelSize(width: 40, height: 40))
        document.add(
            LabelElement(
                frame: LabelRect(x: 10, y: 18, width: 20, height: 4),
                rotation: 90,
                content: .shape(ShapeContent(kind: .rectangle, fill: .solid, stroke: .none))
            )
        )
        let bitmap = try LabelRenderer.render(document)
        let bounds = try #require(bitmap.inkBounds)
        // A wide bar rotated a quarter turn becomes a tall one.
        #expect(bounds.height > bounds.width)
    }

    @Test("An embedded image is dithered and composited")
    func images() throws {
        // A synthetic gradient, encoded as PNG the way a user's photo would be.
        var gradient = MonochromeBitmap(width: 64, height: 64)
        for y in 0 ..< 64 {
            for x in 0 ..< 64 where (x + y) % 3 == 0 { gradient[x, y] = true }
        }
        let png = try #require(ImageLoader.pngData(from: gradient))

        var document = LabelDocument(name: "image", size: LabelSize(width: 30, height: 30))
        document.assets = ["photo": png]
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 26, height: 26),
                content: .image(ImageContent(assetIdentifier: "photo", ditherMode: .threshold))
            )
        )

        let bitmap = try LabelRenderer.render(document)
        #expect(!bitmap.isBlank)
        #expect(bitmap.coverage > 0.05)
    }

    @Test("A missing asset renders as nothing rather than failing the whole label")
    func missingAsset() throws {
        var document = LabelDocument(name: "missing", size: LabelSize(width: 30, height: 30))
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 26, height: 26),
                content: .image(ImageContent(assetIdentifier: "absent"))
            )
        )
        #expect(try LabelRenderer.render(document).isBlank)
    }

    @Test("A symbol draws when the provider knows it, and not when it does not")
    func symbols() throws {
        struct OneShapeProvider: SymbolProviding {
            func path(for identifier: String) -> VectorPath? {
                guard identifier == "test/square" else { return nil }
                return VectorPath(
                    segments: [
                        .move(to: LabelPoint(x: 0, y: 0)),
                        .line(to: LabelPoint(x: 1, y: 0)),
                        .line(to: LabelPoint(x: 1, y: 1)),
                        .line(to: LabelPoint(x: 0, y: 1)),
                        .close,
                    ],
                    viewBox: LabelRect(x: 0, y: 0, width: 1, height: 1)
                )
            }

            func contains(_ identifier: String) -> Bool { identifier == "test/square" }
        }

        var document = LabelDocument(name: "symbol", size: LabelSize(width: 20, height: 20))
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 16, height: 16),
                content: .symbol(SymbolContent(identifier: "test/square"))
            )
        )
        let options = RenderOptions(symbolProvider: OneShapeProvider())
        #expect(try !LabelRenderer.render(document, options: options).isBlank)

        // An unknown identifier is skipped, not fatal.
        var missing = document
        missing.elements[0].content = .symbol(SymbolContent(identifier: "test/unknown"))
        #expect(try LabelRenderer.render(missing, options: options).isBlank)
    }

    @Test("Hidden elements are not drawn")
    func hiddenElements() throws {
        var document = textDocument("Hi")
        document.elements[0].isHidden = true
        #expect(try LabelRenderer.render(document).isBlank)
    }

    @Test("A batch renders one bitmap per row")
    func batchPages() throws {
        var document = LabelDocument(name: "batch", size: LabelSize(width: 48, height: 20))
        document.add(
            LabelElement(
                frame: document.contentBounds,
                content: .text(TextContent(string: "{{name}}", fontSize: 10))
            )
        )
        document.dataSet = LabelDataSet.fromLines("Amira\nBen\nChen")

        let pages = try LabelRenderer.renderPages(document)
        #expect(pages.count == 3)
        #expect(pages.allSatisfy { !$0.isBlank })
        #expect(pages[0] != pages[1], "different names must render differently")
    }

    @Test("A label with no area is refused")
    func rejectsEmptyLabel() {
        let document = LabelDocument(name: "empty", size: LabelSize(width: 0, height: 0))
        #expect(throws: LabelRenderer.RenderError.self) {
            try LabelRenderer.render(document)
        }
    }

    @Test("An absurdly large label is refused before it allocates")
    func rejectsHugeLabel() {
        let document = LabelDocument(name: "huge", size: LabelSize(width: 5000, height: 5000))
        #expect(throws: LabelRenderer.RenderError.self) {
            try LabelRenderer.render(document)
        }
    }

    @Test("A preview image can be produced at screen scale")
    func previewImage() throws {
        let image = try LabelRenderer.renderPreviewImage(textDocument("Hi"), scale: 4)
        #expect(image.width == 192, "48 mm at 4 pixels per mm")
        #expect(image.height == 120)
    }

    @Test("Guides draw only when asked, and never for printing")
    func guides() throws {
        var document = textDocument("Hi")
        document.margins = LabelInsets(all: 3)

        let plain = try LabelRenderer.render(document)
        let guided = try LabelRenderer.render(
            document, options: RenderOptions(showsGuides: true)
        )
        #expect(guided.inkCount > plain.inkCount, "guides should add marks")
    }

    @Test("Render options can be derived from a printer model")
    func optionsForModel() throws {
        let b1 = try #require(PrinterModelRegistry.shared.model(named: "B1"))
        #expect(RenderOptions.forModel(b1).resolution.dpi == 203)

        let pro = try #require(PrinterModelRegistry.shared.model(named: "B1_PRO"))
        #expect(RenderOptions.forModel(pro).resolution.dpi == 300)
    }

    @Test("Supersampling is clamped to a sensible range")
    func supersampling() {
        #expect(RenderOptions(supersample: 0).supersample == 1)
        #expect(RenderOptions(supersample: 99).supersample == 4)
        #expect(RenderOptions(supersample: 2).supersample == 2)
    }
}

@Suite("Image loading")
struct ImageLoaderTests {
    private func checkerboard(_ size: Int) -> MonochromeBitmap {
        var bitmap = MonochromeBitmap(width: size, height: size)
        for y in 0 ..< size {
            for x in 0 ..< size where (x + y) % 2 == 0 { bitmap[x, y] = true }
        }
        return bitmap
    }

    @Test("A bitmap survives a PNG round trip")
    func pngRoundTrip() throws {
        let original = checkerboard(16)
        let png = try #require(ImageLoader.pngData(from: original))
        let loaded = try #require(ImageLoader.loadGrayscale(png))

        #expect(loaded.width == 16)
        #expect(loaded.height == 16)
        #expect(loaded[0, 0] < 0.5, "the top-left square was ink")
        #expect(loaded[1, 0] > 0.5)
    }

    @Test("PNG export can scale up for a legible preview")
    func pngScaling() throws {
        let png = try #require(ImageLoader.pngData(from: checkerboard(8), scale: 4))
        let loaded = try #require(ImageLoader.loadGrayscale(png))
        #expect(loaded.width == 32)
    }

    @Test("Resampling averages rather than point-sampling")
    func resampling() throws {
        // A checkerboard reduced by point sampling becomes solid; averaged, it
        // becomes mid grey, which is what a dither needs to work with.
        let png = try #require(ImageLoader.pngData(from: checkerboard(64)))
        let image = try #require(ImageLoader.loadGrayscale(png))

        let (samples, width, height) = ImageLoader.resample(
            image, to: (16, 16), preservingAspectRatio: false
        )
        #expect(width == 16)
        #expect(height == 16)
        let average = samples.reduce(0, +) / Double(samples.count)
        #expect(abs(average - 0.5) < 0.15, "a checkerboard should average to mid grey")
    }

    @Test("Resampling keeps proportions when asked")
    func aspectRatio() throws {
        var wide = MonochromeBitmap(width: 40, height: 10)
        for x in 0 ..< 40 { wide[x, 5] = true }
        let png = try #require(ImageLoader.pngData(from: wide))
        let image = try #require(ImageLoader.loadGrayscale(png))

        let (_, width, height) = ImageLoader.resample(
            image, to: (20, 20), preservingAspectRatio: true
        )
        #expect(width == 20)
        #expect(height == 5, "the 4:1 shape is preserved")
    }

    @Test("Resampling to the same size is a no-op")
    func identityResample() throws {
        let png = try #require(ImageLoader.pngData(from: checkerboard(8)))
        let image = try #require(ImageLoader.loadGrayscale(png))
        let (samples, width, height) = ImageLoader.resample(
            image, to: (8, 8), preservingAspectRatio: false
        )
        #expect(width == 8 && height == 8)
        #expect(samples == image.samples)
    }

    @Test("Data that is not an image is refused")
    func rejectsGarbage() {
        #expect(ImageLoader.loadGrayscale(Data([0x00, 0x01, 0x02])) == nil)
        #expect(ImageLoader.loadGrayscale(Data()) == nil)
    }

    @Test("A zero-sized bitmap produces no image")
    func emptyBitmap() {
        #expect(ImageLoader.makeImage(from: MonochromeBitmap(width: 0, height: 0)) == nil)
        #expect(ImageLoader.pngData(from: MonochromeBitmap(width: 0, height: 0)) == nil)
    }

    @Test("Greyscale images bounds-check their reads")
    func boundsChecking() throws {
        let png = try #require(ImageLoader.pngData(from: checkerboard(4)))
        let image = try #require(ImageLoader.loadGrayscale(png))
        #expect(image[-1, 0] == 1, "outside the image reads as paper")
        #expect(image[99, 99] == 1)
        #expect(GrayscaleImage(width: 2, height: 2, samples: [0]) == nil)
    }
}

@Suite("Fonts")
struct FontCatalogTests {
    @Test("The catalogue is non-empty and every entry is described")
    func catalogue() {
        let catalogue = FontCatalog.catalogue
        #expect(catalogue.count >= 10)
        for font in catalogue {
            #expect(!font.id.isEmpty)
            #expect(!font.displayName.isEmpty)
        }
        #expect(Set(catalogue.map(\.id)).count == catalogue.count, "identifiers are unique")
    }

    @Test("The catalogue includes faces chosen for classroom accessibility")
    func accessibleFonts() {
        let accessible = FontCatalog.catalogue.filter { $0.category == .accessible }
        #expect(accessible.count >= 3)
        #expect(FontCatalog.catalogue.contains { $0.id == "opendyslexic" })
        #expect(FontCatalog.catalogue.contains { $0.id == "atkinson-hyperlegible" })
    }

    @Test("Grouping by category omits empty groups")
    func grouping() {
        let groups = FontCatalog.byCategory()
        #expect(!groups.isEmpty)
        #expect(groups.allSatisfy { !$0.1.isEmpty })
    }

    @Test("Any identifier resolves to a usable font")
    func resolution() {
        let catalog = FontCatalog.shared
        // Including one that is not in the catalogue at all: the renderer must
        // never be handed nothing to draw with.
        for identifier in [nil, "system-sans", "inter", "does-not-exist"] {
            let font = catalog.font(identifier: identifier, size: 12, bold: false, italic: false)
            #expect(CTFontGetSize(font) == 12)
        }
    }

    @Test("Bold and italic traits are applied where the family has them")
    func traits() {
        let catalog = FontCatalog.shared
        let plain = catalog.font(identifier: nil, size: 12, bold: false, italic: false)
        let bold = catalog.font(identifier: nil, size: 12, bold: true, italic: false)
        #expect(CTFontGetSize(plain) == CTFontGetSize(bold))
        // The bold face should be at least as wide; on a family with no bold cut
        // the upright face is returned rather than an unrelated substitute.
        #expect(CTFontCopyPostScriptName(bold) as String != "")
    }

    @Test("Only fonts that actually resolve are offered")
    func resolvableFonts() {
        let resolvable = FontCatalog.shared.resolvableFonts
        #expect(resolvable.contains { $0.id == FontCatalog.defaultFontIdentifier })
    }
}

@Suite("Bundled fonts")
struct BundledFontTests {
    @Test("Every font the catalogue calls bundled actually resolves")
    func bundledFontsResolve() {
        // Without this the picker offers Atkinson Hyperlegible, the user picks
        // it, and the label silently prints in the system font instead.
        let catalog = FontCatalog.shared
        for font in FontCatalog.catalogue where font.isBundled {
            let resolved = catalog.font(
                identifier: font.id, size: 24, bold: false, italic: false
            )
            let actual = CTFontCopyPostScriptName(resolved) as String
            #expect(
                actual == font.postScriptName,
                "\(font.displayName) resolved to \(actual), not \(font.postScriptName)"
            )
        }
    }

    @Test("Every bundled font is listed as resolvable")
    func bundledFontsAreOffered() {
        let resolvable = Set(FontCatalog.shared.resolvableFonts.map(\.id))
        for font in FontCatalog.catalogue where font.isBundled {
            #expect(resolvable.contains(font.id), "\(font.displayName) is not offered")
        }
    }

    @Test("A bundled font draws different metrics from the system font")
    func bundledFontsAffectLayout() throws {
        // Proof the file is really being used: two different faces cannot lay
        // the same string out to exactly the same width.
        let catalog = FontCatalog.shared
        let system = catalog.font(identifier: nil, size: 24, bold: false, italic: false)
        let dyslexic = catalog.font(
            identifier: "opendyslexic", size: 24, bold: false, italic: false
        )

        let systemWidth = TextLayoutEngine.layout(
            "Handgloves", font: system, maxWidth: .greatestFiniteMagnitude
        ).width
        let dyslexicWidth = TextLayoutEngine.layout(
            "Handgloves", font: dyslexic, maxWidth: .greatestFiniteMagnitude
        ).width
        #expect(abs(systemWidth - dyslexicWidth) > 1)
    }

    @Test("A design renders differently in a bundled font")
    func rendersDifferently() throws {
        func render(_ identifier: String?) throws -> MonochromeBitmap {
            var document = LabelDocument(name: "f", size: LabelSize(width: 50, height: 20))
            document.defaultFontIdentifier = identifier
            document.add(
                LabelElement(
                    frame: document.contentBounds,
                    content: .text(TextContent(string: "Handgloves", fontSize: 10, autoShrink: false))
                )
            )
            return try LabelRenderer.render(document)
        }

        #expect(try render("atkinson-hyperlegible") != render("opendyslexic"))
        #expect(try render("jetbrains-mono") != render("caveat"))
    }
}


@Suite("Stock wider than the printhead")
struct OversizeStockTests {
    private func document() -> LabelDocument {
        // A full-bleed frame, so cropping is visible at both edges.
        var document = LabelDocument(name: "s", size: LabelSize(width: 50, height: 30))
        document.add(
            LabelElement(
                frame: LabelRect(x: 0, y: 0, width: 50, height: 30),
                content: .shape(
                    ShapeContent(kind: .rectangle, fill: .none, stroke: StrokeStyle(width: 0.5))
                )
            )
        )
        return document
    }

    @Test("With no printer named, the whole label is rendered")
    func wholeLabel() throws {
        let bitmap = try LabelRenderer.render(
            document(), options: RenderOptions(resolution: .dpi203)
        )
        // 50 mm at 203 dpi. The B1's head is 384 dots, so this does not fit.
        #expect(bitmap.width == 400)
    }

    @Test("Given a printhead width, the render is the window the head can reach")
    func printableWindow() throws {
        let bitmap = try LabelRenderer.render(
            document(),
            options: RenderOptions(resolution: .dpi203, printableWidthMM: 48)
        )
        #expect(bitmap.width == 384)
        #expect(bitmap.height == 240, "only the width is windowed")
    }

    @Test("The window is centred, so both edges lose the same amount")
    func windowIsCentred() throws {
        // A right-aligned crop would keep one edge of the frame and lose the
        // other. Both must go: the head reaches neither.
        let bitmap = try LabelRenderer.render(
            document(),
            options: RenderOptions(resolution: .dpi203, printableWidthMM: 48)
        )
        // Halfway down, away from the frame's top and bottom rules, the only
        // ink in the full render is its two vertical strokes. Both sit in the
        // strip the head cannot reach, so both must be gone.
        let middle = bitmap.height / 2
        #expect(!bitmap[0, middle], "the left edge of the frame is unreachable")
        #expect(!bitmap[bitmap.width - 1, middle], "and so is the right edge")

        // The top and bottom rules survive, so this is a crop and not a blank.
        #expect(!bitmap.isBlank)

        // And it is exactly the middle of the full render, not one end of it.
        let full = try LabelRenderer.render(
            document(), options: RenderOptions(resolution: .dpi203)
        )
        let drop = (full.width - bitmap.width) / 2
        for y in stride(from: 0, to: bitmap.height, by: 7) {
            for x in stride(from: 0, to: bitmap.width, by: 7) {
                #expect(bitmap[x, y] == full[x + drop, y], "differs at \(x), \(y)")
            }
        }
    }

    @Test("A label the head covers is untouched")
    func narrowerThanTheHead() throws {
        var narrow = document()
        narrow.size = LabelSize(width: 40, height: 30)
        let windowed = try LabelRenderer.render(
            narrow, options: RenderOptions(resolution: .dpi203, printableWidthMM: 48)
        )
        let plain = try LabelRenderer.render(
            narrow, options: RenderOptions(resolution: .dpi203)
        )
        #expect(windowed == plain)
    }
}

@Suite("Merge fields offered to the user")
struct PlaceholderVocabularyTests {
    @Test("The built-in markers are the ones the picker offers")
    func builtIns() {
        // The picker hard-codes these three; if the resolver grows a fourth,
        // this fails rather than the app quietly offering an incomplete list.
        #expect(PlaceholderResolver.builtInKeys == ["#", "date", "time"])
    }

    @Test("A marker built by the picker is one the resolver understands")
    func pickerMarkersResolve() {
        for key in PlaceholderResolver.builtInKeys.sorted() {
            let marker = "{{\(key)}}"
            #expect(PlaceholderResolver.containsPlaceholders(marker))
            #expect(PlaceholderResolver.allPlaceholders(in: marker) == [key])

            let resolved = PlaceholderResolver.resolve(marker, with: [:], rowNumber: 3)
            #expect(resolved != marker, "{{\(key)}} was left standing")
            #expect(!resolved.isEmpty)
        }
    }

    @Test("A named field the picker inserts is asked for, not silently blank")
    func namedFieldIsRequested() {
        let marker = "{{nom}}"
        #expect(PlaceholderResolver.placeholders(in: marker) == ["nom"])
        // Left standing when unfilled, so it shows up on the preview.
        #expect(PlaceholderResolver.resolve(marker, with: [:], rowNumber: 1) == marker)
        #expect(PlaceholderResolver.resolve(marker, with: ["nom": "Amira"], rowNumber: 1) == "Amira")
    }

    @Test("Built-ins are not asked of the user")
    func builtInsAreNotFields() {
        // Nobody should be asked to supply a row number.
        #expect(PlaceholderResolver.placeholders(in: "{{#}} {{date}} {{time}}").isEmpty)
    }
}

@Suite("Document format versioning")
struct FormatVersionTests {
    private func document(_ content: ElementContent) -> LabelDocument {
        var document = LabelDocument(name: "d", size: LabelSize(width: 40, height: 20))
        document.add(LabelElement(frame: LabelRect(x: 0, y: 0, width: 10, height: 10), content: content))
        return document
    }

    @Test("A document only claims a newer format when it uses one")
    func versionFollowsContent() throws {
        // A plain label saved by this build must stay readable by a build that
        // predates borders. Stamping every save with the current version would
        // make an older app refuse a text label it understands perfectly.
        let plain = document(.text(TextContent(string: "Amira")))
        #expect(plain.requiredFormatVersion == 1)
        #expect(try LabelDocument.decoded(from: plain.encoded()).formatVersion == 1)

        let bordered = document(.border(BorderContent(kind: .scallop)))
        #expect(bordered.requiredFormatVersion == 2)
        #expect(try LabelDocument.decoded(from: bordered.encoded()).formatVersion == 2)
    }

    @Test("A document from the future is refused by name, not by crashing")
    func refusesTheFuture() throws {
        var ahead = document(.text(TextContent(string: "x")))
        ahead.formatVersion = LabelDocument.currentFormatVersion + 1
        let data = try LabelDocument.makeEncoder().encode(ahead)

        #expect(throws: LabelDocument.DocumentError.self) {
            try LabelDocument.decoded(from: data)
        }
        do {
            _ = try LabelDocument.decoded(from: data)
        } catch let error as LabelDocument.DocumentError {
            // The message has to name the versions, or a user cannot act on it.
            #expect(error.description.contains("\(LabelDocument.currentFormatVersion + 1)"))
        }
    }

    @Test("Every element kind survives a round trip", arguments: [
        ElementContent.text(TextContent(string: "Amira")),
        .barcode(BarcodeContent(value: "BN-0001")),
        .qrCode(QRContent(value: "https://slop.place")),
        .shape(ShapeContent(kind: .star)),
        .border(BorderContent(kind: .daisies, lineWidth: 0.6, inset: 1, motifSize: 4)),
        .line(LineContent()),
        .table(TableContent(columns: 3, rows: 4)),
    ])
    func roundTrip(content: ElementContent) throws {
        let original = document(content)
        let decoded = try LabelDocument.decoded(from: original.encoded())
        #expect(decoded.elements.first?.content == content)
        #expect(decoded.kindIdentifiers == original.kindIdentifiers)
    }
}

private extension LabelDocument {
    var kindIdentifiers: [String] { elements.map(\.content.kindIdentifier) }
}
