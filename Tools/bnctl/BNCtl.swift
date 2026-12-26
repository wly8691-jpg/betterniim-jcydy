import Foundation
import LabelKit
import NiimbotKit
import NiimbotTransport
import StencilKit

// bnctl — the hardware harness for BetterNiim.
//
// Everything the app does to a printer can be done here from a terminal, which
// is what makes end-to-end verification against a real device reproducible: the
// commands in docs/TESTING.md are literally the ones run to qualify a model.

@main
struct BNCtl {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let command = arguments.first else {
            printUsage()
            exit(2)
        }
        let options = Options(arguments: Array(arguments.dropFirst()))

        do {
            switch command {
            case "scan": try await scan(options)
            case "info": try await info(options)
            case "watch": try await watch(options)
            case "models": models(options)
            case "templates": try templates(options)
            case "clipart": try clipart(options)
            case "borders": try borders(options)
            case "probe": try await probe(options)
            case "render": try render(options)
            case "print": try await printLabel(options)
            case "help", "--help", "-h": printUsage()
            default:
                FileHandle.standardError.write(Data("unknown command: \(command)\n".utf8))
                printUsage()
                exit(2)
            }
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
    }

    // MARK: - Commands

    static func scan(_ options: Options) async throws {
        let seconds = options.double("seconds") ?? 6
        let availability = await BluetoothStack.shared.waitUntilReady()
        guard availability.isUsable else {
            throw TransportError.bluetoothUnavailable(availability)
        }

        print("Scanning for \(Int(seconds))s…\n")
        var seen: [UUID: DiscoveredPrinter] = [:]

        for await printer in BluetoothStack.shared.scan(for: .seconds(seconds)) where seen[printer.id] == nil {
            seen[printer.id] = printer
            report(printer)
        }
        BluetoothStack.shared.stopScanning()

        if seen.isEmpty {
            print("No NIIMBOT printers found. Is the printer switched on and out of the vendor app?")
        } else {
            print("\n\(seen.count) printer(s).")
        }
    }

    static func report(_ printer: DiscoveredPrinter) {
        let model = printer.modelGuess.map { "\($0.displayName) [\($0.supportTier.rawValue)]" }
            ?? "unrecognised model"
        print("  \(printer.name)")
        print("    id       \(printer.id.uuidString)")
        print("    signal   \(printer.rssi) dBm (\(printer.signalBars)/4)")
        print("    model    \(model)")
        if let guess = printer.modelGuess {
            print("    head     \(guess.printheadPixels) dots @ \(guess.dpi) dpi "
                + "(\(String(format: "%.1f", guess.printableWidthMM)) mm)")
        }
        print("    service  \(printer.advertisesNiimbotService ? "advertised" : "not advertised")")
        print("")
    }

    static func info(_ options: Options) async throws {
        let session = try await connect(options)
        let identity = await session.identity
        let model = await session.model

        print("Connected to \(await session.transportName)\n")
        print("  model        \(model.displayName) (\(model.model))")
        print("  support      \(model.supportTier.rawValue)")
        print("  model id     \(identity.modelID.map(String.init) ?? "—")")
        print("  protocol     v\(identity.protocolVersion.map(String.init) ?? "—")")
        print("  connect      \(identity.connectResult.map { "\($0)" } ?? "—")")
        print("  serial       \(identity.serialNumber ?? "—")")
        print("  bluetooth    \(identity.bluetoothAddress ?? "—")")
        print("  firmware     sw \(identity.softwareVersion ?? "—")  hw \(identity.hardwareVersion ?? "—")")
        print("  battery      \(identity.chargeLevel.map { "\(Int($0.fraction * 100))%" } ?? "—")")
        print("  label type   \(identity.labelType?.identifier ?? "—")")
        print("  shutdown     \(identity.autoShutdownTime.map { "\($0)" } ?? "—")")
        print("  head         \(model.printheadPixels) dots @ \(model.dpi) dpi "
            + "(\(String(format: "%.1f", model.printableWidthMM)) mm)")
        print("  density      \(model.densityMin)–\(model.densityMax), default \(model.densityDefault)")
        print("  paper types  \(model.paperTypes.map(\.identifier).joined(separator: ", "))")
        print("  print family \(model.printTaskFamily(protocolVersion: identity.protocolVersion).rawValue)")

        if let heartbeat = try? await session.readHeartbeat() {
            print("\n  heartbeat")
            print("    lid closed      \(describe(heartbeat.lidClosed))")
            print("    paper inserted  \(describe(heartbeat.paperInserted))")
            print("    paper RFID      \(describe(heartbeat.paperRFIDRead))")
            print("    charge          \(heartbeat.chargeLevel.map { "\(Int($0.fraction * 100))%" } ?? "—")")
            if let temperature = heartbeat.temperature { print("    temperature     \(temperature)") }
            print("    ready to print  \(heartbeat.isReadyToPrint ? "yes" : "no — \(heartbeat.blockingConditions.map(\.identifier).joined(separator: ", "))")")
        }

        if let rfid = try? await session.readRFID() {
            print("\n  label roll")
            if rfid.tagPresent {
                print("    barcode    \(rfid.barcode)")
                print("    serial     \(rfid.serialNumber)")
                print("    uuid       \(rfid.uuid)")
                print("    type       \(rfid.consumableType.identifier)")
                print("    used       \(rfid.usedLabels) of \(rfid.totalLabels)"
                    + (rfid.remainingLabels.map { " (\($0) left)" } ?? ""))
            } else {
                print("    no NFC tag detected")
            }
        }

        await session.close()
    }

    /// Follow the printer's live state, which is how lid and paper sensors were mapped.
    static func watch(_ options: Options) async throws {
        let session = try await connect(options)
        await session.startHeartbeat(interval: .seconds(1))
        print("Watching. Ctrl-C to stop.\n")

        for await event in await session.events() {
            switch event {
            case let .heartbeat(data):
                print("[\(timestamp())] lid=\(describe(data.lidClosed)) "
                    + "paper=\(describe(data.paperInserted)) "
                    + "rfid=\(describe(data.paperRFIDRead)) "
                    + "charge=\(data.chargeLevel.map { "\(Int($0.fraction * 100))%" } ?? "—") "
                    + "ready=\(data.isReadyToPrint ? "yes" : "no")")
            case let .linkQuality(dropped, corrupt) where dropped > 0 || corrupt > 0:
                print("[\(timestamp())] link: \(dropped) bytes dropped, \(corrupt) corrupt packets")
            case .disconnected:
                print("[\(timestamp())] disconnected")
                return
            default:
                break
            }
        }
    }

    static func models(_ options: Options) {
        let registry = PrinterModelRegistry.shared
        let tierFilter = options.string("tier").flatMap(SupportTier.init(rawValue:))
        let models = tierFilter.map(registry.models(tier:)) ?? registry.models

        func column(_ value: String, _ width: Int) -> String {
            value.count >= width ? value : value + String(repeating: " ", count: width - value.count)
        }

        print(column("MODEL", 14) + column("DPI", 6) + column("HEAD", 6)
            + column("WIDTH", 9) + column("FAMILY", 10) + "SUPPORT")
        for model in models {
            print(
                column(model.model, 14)
                    + column("\(model.dpi)", 6)
                    + column("\(model.printheadPixels)", 6)
                    + column(String(format: "%.1f mm", model.printableWidthMM), 9)
                    + column(model.printTaskFamily.rawValue, 10)
                    + model.supportTier.rawValue
            )
        }
        print("\n\(models.count) models"
            + (tierFilter.map { " at tier \($0.rawValue)" } ?? "")
            + ". \(registry.models(tier: .verified).count) verified on hardware.")
    }


    /// Dump the raw bytes of every printer-info field.
    ///
    /// This is the tool the protocol notes are written from: it shows what the
    /// firmware actually sends, before any interpretation, which is the only way
    /// to settle a question like whether an address arrives most or least
    /// significant byte first.
    /// Render every border to one sheet.
    ///
    /// The check that matters for procedural artwork: a style can be geometry
    /// that compiles, land entirely inside its box, and still look like
    /// nothing. The only way to know is to look at all of them at once. Drawn
    /// through the same renderer the printer uses, so what is on the sheet is
    /// what would come out of the machine.
    static func borders(_ options: Options) throws {
        let kinds = BorderKind.allCases
        let columns = 6
        let rows = (kinds.count + columns - 1) / columns
        let cell = LabelSize(width: 52, height: 30)

        var sheet = LabelDocument(
            name: "Borders",
            size: LabelSize(
                width: cell.width * Double(columns),
                height: cell.height * Double(rows)
            ),
            margins: .zero
        )

        for (index, kind) in kinds.enumerated() {
            let column = Double(index % columns)
            let row = Double(index / columns)
            sheet.add(
                LabelElement(
                    frame: LabelRect(
                        x: column * cell.width + 3,
                        y: row * cell.height + 3,
                        width: cell.width - 6,
                        height: cell.height - 11
                    ),
                    content: .border(BorderContent(kind: kind, lineWidth: 0.4, inset: 0))
                )
            )
            sheet.add(
                LabelElement(
                    frame: LabelRect(
                        x: column * cell.width + 3,
                        y: row * cell.height + cell.height - 7.5,
                        width: cell.width - 6,
                        height: 4.5
                    ),
                    content: .text(
                        TextContent(
                            string: kind.rawValue,
                            fontSize: 3.2,
                            horizontalAlignment: .center,
                            autoShrink: true,
                            minimumFontSize: 2,
                            wraps: false
                        )
                    )
                )
            )
        }

        let bitmap = try LabelRenderer.render(
            sheet, options: RenderOptions(resolution: .dpi203)
        )
        let path = options.string("out") ?? "borders.png"
        guard let data = ImageLoader.pngData(from: bitmap, scale: 2) else {
            throw TransportError.writeFailed("could not encode PNG")
        }
        try data.write(to: URL(fileURLWithPath: path))

        print("\(kinds.count) borders in \(BorderKind.Family.allCases.count) families → \(path)")
        print("\(bitmap.width)×\(bitmap.height) dots, \(String(format: "%.1f", bitmap.coverage * 100))% ink\n")
        for family in BorderKind.Family.allCases {
            let names = kinds.filter { $0.family == family }.map(\.rawValue)
            print("  \(family.rawValue) (\(names.count)): \(names.joined(separator: ", "))")
        }
    }

    static func probe(_ options: Options) async throws {
        let session = try await connect(options)
        print("Raw printer info responses\n")
        for type in PrinterInfoType.allCases {
            let packet = try? await session.send(
                PacketBuilder.printerInfo(type), timeout: .milliseconds(700)
            )
            let bytes = packet?.data.hexString() ?? "<no response>"
            let ascii = packet.map { candidate -> String in
                String(decoding: candidate.data.map { $0 >= 32 && $0 < 127 ? $0 : 46 }, as: UTF8.self)
            } ?? ""
            print(String(format: "  %-20@ %-28@ %@",
                         "\(type)" as NSString, bytes as NSString, ascii as NSString))
        }

        // Read-only whole commands, for the fields printer-info does not cover.
        // Nothing here changes printer state; the setters are deliberately
        // absent so a probe can never leave a printer differently configured.
        let readOnly: [(RequestCommand, [UInt8])] = [
            (.printerStatusData, [0x01]),
            (.printerConfig, [0x01]),
            (.printerConfig2, [0x01]),
            (.rfidInfo, [0x01]),
            (.rfidInfo2, [0x01]),
            (.rfidSuccessTimes, [0x01]),
            (.getPrinterUsage, [0x01]),
            (.getPrintQuality, [0x01]),
            (.getVolumeLevel, [0x01]),
            (.getKeyFunction, [0x01]),
            (.getCompress, [0x01]),
            (.getPrinterFree, [0x01]),
            (.tubeTypeAndWidth, [0x01]),
            (.getCurrentTimeFormatOrTemplateInfo, [0x01]),
            (.getTemplateHistory, [0x01]),
            (.soundSettings, [0x01]),
            (.halfCut, [0x01]),
            (.antiFake, [0x01]),
            (.printerLog, [0x01]),
        ]

        print("\nRaw responses to read-only commands\n")
        for (command, payload) in readOnly {
            let packet = try? await session.send(
                NiimbotPacket(request: command, data: payload),
                timeout: .milliseconds(700)
            )
            let bytes = packet?.data.hexString() ?? "<no response>"
            let ascii = packet.map { candidate -> String in
                String(decoding: candidate.data.map { $0 >= 32 && $0 < 127 ? $0 : 46 }, as: UTF8.self)
            } ?? ""
            print(String(format: "  %-36@ %-40@ %@",
                         "\(command)" as NSString, bytes as NSString, ascii as NSString))
        }
        await session.close()
    }

    /// List the template library and optionally render every preview.
    ///
    /// Rendering all of them is the check that matters: a template can compile,
    /// place every element inside the label, and still look wrong.
    static func templates(_ options: Options) throws {
        let library = TemplateLibrary.shared
        let query = options.string("search")
        let matches = query.map(library.search) ?? library.templates

        print("\(matches.count) of \(library.count) templates"
            + " in \(library.populatedCategories.count) categories\n")

        var lastCategory: TemplateCategory?
        for template in matches.sorted(by: { ($0.category.rawValue, $0.id) < ($1.category.rawValue, $1.id) }) {
            if template.category != lastCategory {
                print("  \(template.category.englishName)")
                lastCategory = template.category
            }
            let size = template.preferredSize
            print("    \(template.id.padding(toLength: 26, withPad: " ", startingAt: 0)) "
                + "\(String(format: "%.0fx%.0f mm", size.width, size.height).padding(toLength: 12, withPad: " ", startingAt: 0))"
                + "\(template.fields.count) fields  \(template.summary)")
        }

        guard let directory = options.string("out") else { return }
        try FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: true
        )

        let renderOptions = RenderOptions(
            resolution: Resolution(dpi: options.int("dpi") ?? 300),
            symbolProvider: ClipartCatalog.shared
        )
        var written = 0
        var problems: [String] = []

        for template in matches {
            let document = template.makePreview()
            do {
                let bitmap = try LabelRenderer.render(document, options: renderOptions)
                if bitmap.isBlank { problems.append("\(template.id): rendered blank") }
                if !document.overflowingElements().isEmpty {
                    problems.append("\(template.id): \(document.overflowingElements().count) elements overflow the label")
                }
                if let data = ImageLoader.pngData(from: bitmap, scale: 2) {
                    try data.write(
                        to: URL(fileURLWithPath: directory)
                            .appendingPathComponent("\(template.id).png")
                    )
                    written += 1
                }
            } catch {
                problems.append("\(template.id): \(error)")
            }
        }

        print("\nWrote \(written) previews to \(directory)")
        for problem in problems { print("  ! \(problem)") }
        if problems.isEmpty { print("  no blank or overflowing previews") }
    }

    /// Search the artwork catalogue, and optionally render what was found.
    ///
    /// The contact sheet is how the asset pipeline is checked by eye: a
    /// catalogue can parse cleanly and still be full of drawings that come out
    /// as blobs because the stroke and fill distinction was lost.
    static func clipart(_ options: Options) throws {
        let catalogue = ClipartCatalog.shared
        guard !catalogue.isEmpty else {
            print("No artwork bundled. Run `make artwork` — see docs/ARTWORK.md.")
            return
        }

        if options.flag("sets") {
            for set in catalogue.sets {
                print("  \(set.id.padding(toLength: 12, withPad: " ", startingAt: 0)) "
                    + "\(String(set.iconCount).padding(toLength: 7, withPad: " ", startingAt: 0)) "
                    + "\(set.licence)  \(set.homepage)")
            }
            print("\n\(catalogue.count) drawings in \(catalogue.categories.count) categories")
            return
        }

        let query = options.string("search") ?? ""
        let results = catalogue.search(query, limit: options.int("limit") ?? 40)
        print("\(results.count) result(s) for “\(query)”\n")
        for entry in results.prefix(40) {
            print("  \(entry.id.padding(toLength: 34, withPad: " ", startingAt: 0)) "
                + "\(entry.category.padding(toLength: 12, withPad: " ", startingAt: 0)) "
                + "\(entry.isStroked ? "stroked" : "filled ")  \(entry.tags.prefix(5).joined(separator: ", "))")
        }

        guard let path = options.string("out") else { return }

        // Contact sheet: a grid of whatever the search found, drawn through the
        // real renderer at real print resolution.
        let columns = 8
        let rows = max(1, (results.count + columns - 1) / columns)
        let cell = 12.0
        var document = LabelDocument(
            name: "contact sheet",
            size: LabelSize(width: cell * Double(columns), height: cell * Double(rows)),
            margins: .zero
        )
        for (index, entry) in results.enumerated() {
            let column = index % columns
            let row = index / columns
            guard var content = catalogue.symbolContent(for: entry.id) else { continue }
            content.preservesAspectRatio = true
            document.add(
                LabelElement(
                    frame: LabelRect(
                        x: Double(column) * cell + 1,
                        y: Double(row) * cell + 1,
                        width: cell - 2,
                        height: cell - 2
                    ),
                    content: .symbol(content)
                )
            )
        }

        let bitmap = try LabelRenderer.render(
            document,
            options: RenderOptions(
                resolution: Resolution(dpi: options.int("dpi") ?? 300),
                symbolProvider: catalogue
            )
        )
        guard let data = ImageLoader.pngData(from: bitmap, scale: 2) else { return }
        try data.write(to: URL(fileURLWithPath: path))
        print("\nWrote \(path) — \(bitmap.width)×\(bitmap.height) dots, "
            + "\(String(format: "%.1f%%", bitmap.coverage * 100)) coverage")
    }

    // MARK: - Label building

    /// Compose a label from the command-line options.
    ///
    /// Deliberately simple — one text block, optionally a barcode and a QR code.
    /// The app builds far richer documents; this exists so that the printing
    /// path can be exercised from a script.
    static func buildDocument(_ options: Options) -> LabelDocument {
        if options.flag("calibration") { return calibrationDocument(options) }

        // A template from the library, so the whole stencil path can be driven
        // against real hardware and not only against the renderer.
        if let identifier = options.string("template") {
            guard let template = TemplateLibrary.shared.template(id: identifier) else {
                FileHandle.standardError.write(
                    Data("unknown template: \(identifier)\n".utf8)
                )
                exit(2)
            }
            var values: [String: String] = [:]
            for field in template.fields where !field.defaultValue.isEmpty {
                values[field.id] = field.defaultValue
            }
            // `--field key=value`, repeatable via `--fields k=v,k2=v2`.
            for pair in (options.string("fields") ?? "").split(separator: ",") {
                let parts = pair.split(separator: "=", maxSplits: 1)
                if parts.count == 2 {
                    values[String(parts[0]).trimmingCharacters(in: .whitespaces)] =
                        String(parts[1]).trimmingCharacters(in: .whitespaces)
                }
            }
            for field in template.fields where values[field.id] == nil {
                values[field.id] = field.placeholder
            }

            let size = LabelSize(
                width: options.double("width") ?? template.preferredSize.width,
                height: options.double("height") ?? template.preferredSize.height
            )

            // With `--list`, the named field is left as a merge marker and the
            // list drives it — one label per entry, the way a class set prints.
            if let list = options.string("list") {
                let field = options.string("list-field")
                    ?? template.fields.first { $0.isRequired && $0.defaultValue.isEmpty }?.id
                    ?? "name"
                values[field] = ""

                var document = template.makeDocument(
                    TemplateContext(size: size, values: values)
                )
                var fixed = values
                fixed[field] = nil
                document.elements = document.elements.map { $0.resolving(fixed) }
                document.dataSet = LabelDataSet.fromLines(
                    list.split(separator: ",").map(String.init).joined(separator: "\n"),
                    column: field
                )
                return document
            }

            var document = template.makeDocument(
                TemplateContext(size: size, values: values)
            )
            // Resolve any leftover markers so a hardware print is not covered in
            // {{braces}}.
            document.elements = document.elements.map { $0.resolving(values) }
            return document
        }

        return withBorder(buildSimpleDocument(options), options)
    }

    /// Wrap a document in a border, so the library can be printed and not only
    /// looked at on a contact sheet.
    static func withBorder(_ document: LabelDocument, _ options: Options) -> LabelDocument {
        guard let name = options.string("border") else { return document }
        guard let kind = BorderKind(rawValue: name) else {
            let known = BorderKind.allCases.map(\.rawValue).joined(separator: ", ")
            FileHandle.standardError.write(
                Data("unknown border: \(name)\n\nknown: \(known)\n".utf8)
            )
            exit(2)
        }
        var copy = document
        copy.elements.insert(
            LabelElement(
                frame: LabelRect(
                    x: 0, y: 0,
                    width: copy.size.width, height: copy.size.height
                ),
                content: .border(
                    BorderContent(
                        kind: kind,
                        lineWidth: options.double("border-width") ?? 0.4,
                        inset: options.double("border-inset") ?? 1,
                        motifSize: options.double("border-size") ?? 3
                    )
                )
            ),
            at: 0
        )
        return copy
    }

    /// The alignment label, shared with the app so both measure the same way.
    static func calibrationDocument(_ options: Options) -> LabelDocument {
        CalibrationLabel.makeDocument(
            size: LabelSize(
                width: options.double("width") ?? 48,
                height: options.double("height") ?? 30
            )
        )
    }

    static func buildSimpleDocument(_ options: Options) -> LabelDocument {
        let width = options.double("width") ?? 48
        let height = options.double("height") ?? 30
        let text = (options.string("text") ?? "BetterNiim")
            .replacingOccurrences(of: "\\n", with: "\n")

        var document = LabelDocument(
            name: "bnctl",
            size: LabelSize(width: width, height: height),
            margins: LabelInsets(all: 1.5)
        )
        document.defaultFontIdentifier = options.string("font")

        let hasBarcode = options.string("barcode") != nil
        let hasQR = options.string("qr") != nil
        let content = document.contentBounds

        var textFrame = content
        if hasBarcode {
            textFrame.size.height = content.height * 0.55
        }
        if hasQR {
            textFrame.size.width = content.width - content.height * 0.9
        }

        document.add(
            LabelElement(
                frame: textFrame,
                content: .text(
                    TextContent(
                        string: text,
                        isBold: true,
                        horizontalAlignment: .center,
                        verticalAlignment: .middle,
                        autoShrink: true
                    )
                )
            )
        )

        if let identifier = options.string("symbol"),
           let symbol = ClipartCatalog.shared.symbolContent(for: identifier)
        {
            let side = content.height * 0.8
            document.add(
                LabelElement(
                    frame: LabelRect(
                        x: content.x,
                        y: content.y + (content.height - side) / 2,
                        width: side,
                        height: side
                    ),
                    content: .symbol(symbol)
                )
            )
        }

        if let value = options.string("qr") {
            let side = content.height * 0.85
            document.add(
                LabelElement(
                    frame: LabelRect(
                        x: content.maxX - side,
                        y: content.y + (content.height - side) / 2,
                        width: side,
                        height: side
                    ),
                    content: .qrCode(QRContent(value: value, correctionLevel: .medium))
                )
            )
        }

        if let value = options.string("barcode") {
            document.add(
                LabelElement(
                    frame: LabelRect(
                        x: content.x,
                        y: content.y + content.height * 0.58,
                        width: hasQR ? textFrame.width : content.width,
                        height: content.height * 0.42
                    ),
                    content: .barcode(BarcodeContent(value: value, symbology: .code128))
                )
            )
        }

        return document
    }

    static func render(_ options: Options) throws {
        let document = buildDocument(options)
        let dpi = options.int("dpi") ?? 203
        let pages = try LabelRenderer.renderPages(
            document,
            options: RenderOptions(
                resolution: Resolution(dpi: dpi),
                symbolProvider: ClipartCatalog.shared,
                verticalOffsetMM: options.double("offset") ?? 0
            )
        )
        guard let bitmap = pages.first else {
            throw TransportError.writeFailed("nothing to render")
        }

        let path = options.string("out") ?? "label.png"
        guard let data = ImageLoader.pngData(from: bitmap, scale: 4) else {
            throw TransportError.writeFailed("could not encode PNG")
        }
        try data.write(to: URL(fileURLWithPath: path))

        // A merged design is several labels; write them all so what would be
        // printed can be checked, not just the first.
        if pages.count > 1 {
            let base = URL(fileURLWithPath: path).deletingPathExtension()
            for (index, page) in pages.enumerated().dropFirst() {
                guard let pageData = ImageLoader.pngData(from: page, scale: 4) else { continue }
                try pageData.write(to: URL(fileURLWithPath: "\(base.path)-\(index + 1).png"))
            }
            print("Wrote \(pages.count) pages")
        }

        print("Rendered \(bitmap.width)×\(bitmap.height) dots "
            + "(\(String(format: "%.1f", document.size.width))×"
            + "\(String(format: "%.1f", document.size.height)) mm at \(dpi) dpi)")
        print("Ink coverage \(String(format: "%.1f%%", bitmap.coverage * 100))")
        if let bounds = bitmap.inkBounds {
            print("Ink bounds   x=\(bounds.x) y=\(bounds.y) "
                + "\(bounds.width)×\(bounds.height) dots")
        }
        print("Wrote \(path)")
    }

    static func printLabel(_ options: Options) async throws {
        let session = try await connect(options)
        let model = await session.model
        let identity = await session.identity

        let document = buildDocument(options)
        var renderOptions = RenderOptions.forModel(model)
        renderOptions.symbolProvider = ClipartCatalog.shared
        renderOptions.verticalOffsetMM = options.double("offset") ?? 0

        // Every page, not just the first: a merged list is several labels, and
        // rendering only page one silently prints one of thirty.
        let bitmaps = try LabelRenderer.renderPages(document, options: renderOptions)
        guard let bitmap = bitmaps.first else {
            throw TransportError.writeFailed("nothing to print")
        }

        print("Printer  \(model.displayName) — \(model.printheadPixels) dots @ \(model.dpi) dpi")
        print("Label    \(String(format: "%.1f", document.size.width))×"
            + "\(String(format: "%.1f", document.size.height)) mm "
            + "→ \(bitmap.width)×\(bitmap.height) dots"
            + (bitmaps.count > 1 ? "  ×\(bitmaps.count) pages" : ""))
        print("Coverage \(String(format: "%.1f%%", bitmap.coverage * 100))")

        if options.flag("preview"), let data = ImageLoader.pngData(from: bitmap, scale: 4) {
            let path = options.string("out") ?? "print-preview.png"
            try data.write(to: URL(fileURLWithPath: path))
            print("Preview  \(path)")
        }

        let unresolved = document.unresolvedMarkers()
        if !unresolved.isEmpty, !options.flag("allow-blanks") {
            throw TransportError.writeFailed(
                "this label would print "
                    + unresolved.sorted().map { "{{\($0)}}" }.joined(separator: ", ")
                    + " literally — fill the fields, pass --list, or --allow-blanks"
            )
        }

        if let heartbeat = try? await session.readHeartbeat(), !heartbeat.isReadyToPrint {
            let reasons = heartbeat.blockingConditions.map(\.identifier).joined(separator: ", ")
            throw TransportError.writeFailed("printer not ready: \(reasons)")
        }

        let copies = options.int("copies") ?? 1
        var printOptions = PrintOptions(
            labelType: identity.labelType ?? .withGaps,
            density: options.int("density") ?? model.densityDefault
        )
        printOptions.allowIndexedRows = !options.flag("no-indexed-rows")

        let plan = try PrintPlanner.plan(
            pages: bitmaps.map {
                PrintPage(
                    image: ImageEncoder.encode($0, direction: model.printDirection),
                    copies: copies
                )
            },
            model: model,
            protocolVersion: identity.protocolVersion,
            options: printOptions
        )

        print("Plan     \(plan.family.rawValue) family, \(plan.packets.count) packets, "
            + "\(plan.declaredPageCount) label(s), density \(printOptions.density)")

        let progressTask = Task { [session] in
            for await event in await session.events() {
                if case let .progress(progress) = event, progress.printProgress > 0 {
                    print("         page \(progress.page)/\(progress.totalPages) "
                        + "print \(progress.printProgress)% feed \(progress.feedProgress)%")
                }
            }
        }

        let started = ContinuousClock.now
        try await session.execute(plan)
        progressTask.cancel()

        let elapsed = ContinuousClock.now - started
        let seconds = Double(elapsed.components.seconds)
            + Double(elapsed.components.attoseconds) / 1e18
        print(String(format: "Printed in %.1fs", seconds))
        await session.close()
    }

    // MARK: - Helpers

    static func connect(_ options: Options) async throws -> PrinterSession {
        let transport = try await resolveTransport(options)
        let session = PrinterSession(transport: transport)
        _ = try await session.open()
        return session
    }

    /// Resolve `--id` (a peripheral UUID) or `--name` (a prefix match) to a transport.
    static func resolveTransport(_ options: Options) async throws -> any PrinterTransport {
        if let raw = options.string("id"), let id = UUID(uuidString: raw) {
            return try await BLEPrinterTransport.locate(peripheralID: id)
        }

        let namePrefix = options.string("name")
        let availability = await BluetoothStack.shared.waitUntilReady()
        guard availability.isUsable else {
            throw TransportError.bluetoothUnavailable(availability)
        }

        let timeout = Duration.seconds(options.double("timeout") ?? 10)
        for await printer in BluetoothStack.shared.scan(for: timeout) {
            let matches = namePrefix.map {
                printer.name.lowercased().hasPrefix($0.lowercased())
            } ?? true
            guard matches else { continue }
            BluetoothStack.shared.stopScanning()
            if let transport = BLEPrinterTransport(peripheralID: printer.id) { return transport }
        }
        throw TransportError.deviceNotFound(namePrefix ?? "any NIIMBOT printer")
    }

    static func describe(_ value: Bool?) -> String {
        guard let value else { return "—" }
        return value ? "yes" : "no"
    }

    static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }

    static func printUsage() {
        print("""
        bnctl — BetterNiim printer harness

        USAGE
          bnctl <command> [options]

        COMMANDS
          scan     Discover NIIMBOT printers over Bluetooth
          info     Connect and dump everything the printer reports
          watch    Stream heartbeat and link state until interrupted
          models   List the printer registry
          templates List the template library, or render previews as PNGs
          clipart  Search the artwork catalogue, or render a contact sheet
          borders  Render every border style to a PNG contact sheet
          probe    Dump every raw info response, for protocol work
          render   Render a label to a PNG without printing
          print    Render a label and print it

        OPTIONS
          --id <uuid>      Connect to a specific peripheral (from `scan`)
          --name <prefix>  Connect to the first printer whose name starts with this
          --seconds <n>    Scan duration (default 6)
          --timeout <n>    Connect timeout (default 10)
          --tier <tier>    Filter `models` by verified|communityReported|untested
          --text <string>  Label text; use \\n for a line break
          --width <mm>     Label width in millimetres (default 48)
          --height <mm>    Label height in millimetres (default 30)
          --dpi <n>        Render resolution for `render` (default 203)
          --barcode <val>  Add a Code 128 barcode with this value
          --qr <val>       Add a QR code with this value
          --font <id>      Font identifier (see docs/FONTS.md)
          --density <1-5>  Print density
          --copies <n>     Copies to print
          --template <id>  Build the label from a template (see `bnctl templates`)
          --fields k=v,... Fill a template's fields
          --list a,b,c     Print one label per entry, merged into the template
          --allow-blanks   Print even if a field would come out as {{braces}}
                  --border <kind>  Wrap the label in a border (see `borders`)
          --border-size <mm>  Motif size for a repeating border
          --calibration    Build an alignment label instead of a design
          --offset <mm>    Nudge the design down the label (negative moves it up)
          --out <path>     PNG destination for `render`
          --preview        Write a PNG next to printing, to check the raster

        EXAMPLES
          bnctl scan
          bnctl info --name B1
          bnctl models --tier verified
          bnctl render --text "Reading Corner" --qr https://slop.place --out card.png
          bnctl print --name B1 --text "Table 3" --copies 2
        """)
    }
}

/// Minimal `--key value` parsing.
///
/// BetterNiim ships no third-party dependencies, and a dozen lines here is a
/// smaller cost than a package that would be vendored into every app build.
struct Options {
    private var values: [String: String] = [:]
    private var flags: Set<String> = []

    init(arguments: [String]) {
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            guard argument.hasPrefix("--") else { index += 1; continue }
            let key = String(argument.dropFirst(2))
            if index + 1 < arguments.count, !arguments[index + 1].hasPrefix("--") {
                values[key] = arguments[index + 1]
                index += 2
            } else {
                flags.insert(key)
                index += 1
            }
        }
    }

    func string(_ key: String) -> String? { values[key] }
    func double(_ key: String) -> Double? { values[key].flatMap(Double.init) }
    func int(_ key: String) -> Int? { values[key].flatMap(Int.init) }
    func flag(_ key: String) -> Bool { flags.contains(key) || values[key] == "true" }
}
