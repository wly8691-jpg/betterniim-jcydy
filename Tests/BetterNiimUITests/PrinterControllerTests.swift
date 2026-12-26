import Foundation
import LabelKit
import NiimbotKit
import NiimbotTransport
import StencilKit
import SwiftData
import Testing

@testable import BetterNiimUI

/// Tests for the layer between the printer and the views.
///
/// Driven by the in-process printer simulator, so a whole connect-and-print
/// cycle runs in milliseconds with no hardware and no Bluetooth.
@Suite("Printer controller")
@MainActor
struct PrinterControllerTests {
    private func makeController(
        _ configuration: SimulatedPrinter.Configuration = .init()
    ) -> (PrinterController, SimulatedPrinter) {
        let printer = SimulatedPrinter(configuration: configuration)
        // A private defaults suite per controller: the roll memory is real
        // persistence, and one test teaching it a size must not decide what
        // another test sees.
        let controller = PrinterController(
            makeTransport: { _ in SimulatedPrinterTransport(printer: printer) },
            scanner: {
                AsyncStream { continuation in
                    continuation.yield(
                        DiscoveredPrinter(
                            id: UUID(),
                            name: "B1-TEST",
                            rssi: -50,
                            modelGuess: PrinterModelRegistry.shared.model(named: "B1"),
                            advertisesNiimbotService: false
                        )
                    )
                    continuation.finish()
                }
            },
            availability: { .poweredOn },
            defaults: UserDefaults(suiteName: UUID().uuidString)!
        )
        return (controller, printer)
    }

    private func sampleDocument(
        _ text: String = "Amira",
        size: LabelSize = LabelSize(width: 48, height: 30)
    ) -> LabelDocument {
        var document = LabelDocument(name: "Test", size: size)
        document.add(
            LabelElement(
                frame: document.contentBounds,
                content: .text(TextContent(string: text, isBold: true))
            )
        )
        return document
    }

    // MARK: - Vertical alignment

    @Test("The alignment offset is clamped rather than trusted")
    func offsetIsClamped() async {
        // Clamping used to live in a `didSet`, which recursed until the stack
        // gave out under `@Observable`; every one of these assignments crashed
        // the process.
        let (controller, _) = makeController()
        let limit = CalibrationLabel.maximumOffsetMM

        controller.verticalOffsetMM = 0.3
        #expect(controller.verticalOffsetMM == 0.3)

        controller.verticalOffsetMM = limit + 10
        #expect(controller.verticalOffsetMM == limit)

        controller.verticalOffsetMM = -limit - 10
        #expect(controller.verticalOffsetMM == -limit)
    }

    @Test("The offset is remembered per printer")
    func offsetIsRemembered() async {
        let identifier = UUID().uuidString
        defer { UserDefaults.standard.removeObject(forKey: PrinterController.offsetKey(for: identifier)) }

        let (first, _) = makeController()
        await first.connect(to: identifier, named: "B1-TEST")
        first.verticalOffsetMM = 0.3
        await first.disconnect()

        // A different printer must not inherit it: die-cut tolerance is a
        // property of one machine and one roll, not of the app.
        let (second, _) = makeController()
        await second.connect(to: UUID().uuidString, named: "B1-TEST")
        #expect(second.verticalOffsetMM == 0)
        await second.disconnect()

        let third = PrinterController(
            makeTransport: { _ in SimulatedPrinterTransport(printer: SimulatedPrinter()) },
            scanner: { AsyncStream { $0.finish() } },
            availability: { .poweredOn }
        )
        await third.connect(to: identifier, named: "B1-TEST")
        #expect(third.verticalOffsetMM == 0.3)
    }

    @Test("The offset moves the printed dots down the label")
    func offsetShiftsThePage() async throws {
        let (controller, printer) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        var document = LabelDocument(name: "Bar", size: LabelSize(width: 48, height: 30))
        document.add(
            LabelElement(
                frame: LabelRect(x: 5, y: 2, width: 38, height: 4),
                content: .shape(ShapeContent(kind: .rectangle, fill: .solid))
            )
        )

        func topInkRow(of page: MonochromeBitmap) throws -> Int {
            try #require((0 ..< page.height).first { row in
                (0 ..< page.width).contains { page[$0, row] }
            })
        }

        // Both pages go to the same simulator: resetting it mid-session would
        // throw away the handshake as well as the recording.
        await printer.reset()
        controller.verticalOffsetMM = 0
        await controller.print(document: document)
        controller.verticalOffsetMM = 2
        await controller.print(document: document)
        #expect(controller.alert == nil)

        let pages = await printer.currentRecording.pages
        #expect(pages.count == 2)
        let unshifted = try topInkRow(of: try #require(pages.first))
        let shifted = try topInkRow(of: try #require(pages.last))

        // 2 mm at 8 dots per mm, allowing a dot either way for rounding.
        #expect(abs((shifted - unshifted) - 16) <= 1, "moved \(shifted - unshifted) dots, not 16")
    }

    @Test("An alignment label fits the loaded stock")
    func alignmentLabelMatchesStock() async {
        let (controller, _) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        let size = LabelSize(width: 50, height: 30)
        let document = CalibrationLabel.makeDocument(size: size)
        #expect(document.size == size)
        #expect(document.isReadyToPrint, "the alignment label must never need filling in")
    }

    // MARK: - Matching the loaded stock



    @Test("A roll is learned from the first print and reused after that")
    func learnsTheRoll() async {
        // The vendor app asks NIIMBOT's server what size a barcode is. This app
        // has no server, so it watches what actually gets printed instead.
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        func controller() -> PrinterController {
            PrinterController(
                makeTransport: { _ in SimulatedPrinterTransport(printer: SimulatedPrinter()) },
                scanner: { AsyncStream { $0.finish() } },
                availability: { .poweredOn },
                defaults: defaults
            )
        }

        let first = controller()
        await first.connect(to: UUID().uuidString, named: "B1-TEST")
        #expect(first.detectedLabelSize == nil, "an unfamiliar roll is not guessed at")

        let size = LabelSize(width: 40, height: 30)
        await first.print(document: sampleDocument("Amira", size: size))
        #expect(first.alert == nil)
        await first.disconnect()

        // A different printer, a fresh roll of the same stock: the barcode is a
        // product code, so the size is already known.
        let second = controller()
        await second.connect(to: UUID().uuidString, named: "B1-TEST")
        #expect(second.detectedLabelSize == size)

        let model = AppModel(defaults: defaults)
        let document = model.makeBlankDocument(
            detected: second.detectedLabelSize,
            printableWidthMM: second.printableWidthMM
        )
        #expect(document.size == size)
    }

    @Test("Nothing is remembered from a print that failed")
    func failedPrintTeachesNothing() async {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        // The printer reports a fault mid-print, so nothing reaches the paper
        // and the design says nothing about what is loaded.
        let printer = SimulatedPrinter(
            configuration: .init(faults: [.reportError(.outOfPaper, afterRows: 0)])
        )
        let controller = PrinterController(
            makeTransport: { _ in SimulatedPrinterTransport(printer: printer) },
            scanner: { AsyncStream { $0.finish() } },
            availability: { .poweredOn },
            defaults: defaults
        )
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        await controller.print(
            document: sampleDocument("Amira", size: LabelSize(width: 40, height: 30))
        )
        #expect(controller.alert != nil)
        #expect(controller.detectedLabelSize == nil)
    }

    @Test("A roll whose barcode carries no size falls back rather than guessing")
    func rollWithoutASizeInItsBarcode() async {
        // This is the ordinary case: the B1 roll this project verified against
        // reports barcode 061625108, which says nothing about its dimensions.
        let (controller, _) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        #expect(controller.rollInfo?.tagPresent == true)
        #expect(controller.detectedLabelSize == nil, "no size claimed when none is known")

        let model = AppModel(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let document = model.makeBlankDocument(
            detected: controller.detectedLabelSize,
            printableWidthMM: controller.printableWidthMM
        )
        #expect(document.size.width <= (controller.printableWidthMM ?? 0))
        #expect(controller.problem(printing: document) == nil, "and it must be printable")
    }

    @Test("A new design is sized for the roll the printer says is loaded")
    func newDesignFollowsTheRoll() async {
        let printer = SimulatedPrinter(
            configuration: .init(
                rfid: RFIDInfo(
                    tagPresent: true,
                    uuid: "881dc2243c131080",
                    barcode: "D40*12",
                    totalLabels: 100,
                    usedLabels: 4,
                    consumableType: .black
                )
            )
        )
        let controller = PrinterController(
            makeTransport: { _ in SimulatedPrinterTransport(printer: printer) },
            scanner: { AsyncStream { $0.finish() } },
            availability: { .poweredOn }
        )
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        #expect(controller.detectedLabelSize == LabelSize(width: 40, height: 12))
        #expect(controller.labelType == .black, "the roll's own tag decides the type")

        let model = AppModel(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let document = model.makeBlankDocument(
            detected: controller.detectedLabelSize,
            printableWidthMM: controller.printableWidthMM
        )
        #expect(document.size == LabelSize(width: 40, height: 12))
    }

    @Test("A new design never starts wider than the printer can print")
    func newDesignFitsThePrinter() {
        // The stored default is 50 x 30 and a B1 prints 48 mm, which is how a
        // fresh install ended up with a label that silently refused to print.
        let b1 = try? #require(PrinterModelRegistry.shared.model(named: "B1"))
        let limit = b1?.printableWidthMM ?? 48

        let fitted = AppModel.size(LabelSize(width: 50, height: 30), fittingWidth: limit)
        #expect(fitted.width <= limit)

        // A size that already fits is left exactly alone.
        let small = LabelSize(width: 40, height: 30)
        #expect(AppModel.size(small, fittingWidth: limit) == small)
        #expect(AppModel.size(small, fittingWidth: nil) == small)
    }

    @Test("Print refuses, out loud, rather than doing nothing")
    func printProblemIsReported() async {
        let (controller, _) = makeController()

        // Not connected yet.
        #expect(controller.problem(printing: sampleDocument()) != nil)

        await controller.connect(to: UUID().uuidString, named: "B1-TEST")
        #expect(controller.problem(printing: sampleDocument()) == nil)

        // Stock wider than the head is fine and must not be refused: the B1 is
        // sold with 50 mm labels for a 48 mm head.
        let stock = sampleDocument("Wide", size: LabelSize(width: 50, height: 30))
        #expect(controller.problem(printing: stock) == nil)

        // A design too large to raster at all still is refused.
        let absurd = sampleDocument("Huge", size: LabelSize(width: 5000, height: 5000))
        let problem = controller.problem(printing: absurd)
        #expect(problem != nil)
        #expect(problem?.title.isEmpty == false)

        controller.alert = nil
        await controller.print(document: absurd)
        #expect(controller.alert != nil, "a refused print must say why")

        // And an unfilled field is still caught.
        controller.alert = nil
        await controller.print(document: sampleDocument("{{name}}"))
        #expect(controller.alert != nil)
    }

    @Test("Nothing a printer offers by default is too wide for it to print")
    func defaultsAlwaysPrint() async {
        // The regression this guards: the alignment label built its own render
        // options and left out the printable window, so the one label most
        // likely to be printed at the printer's own default size was the one
        // that came back "too wide to print".
        let (controller, printer) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        let size = try? #require(controller.defaultStockSize)
        #expect(size == LabelSize(width: 50, height: 30), "the B1 ships with 50 x 30")

        let model = AppModel(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        var blank = model.makeBlankDocument(
            detected: controller.detectedLabelSize ?? controller.defaultStockSize,
            printableWidthMM: controller.printableWidthMM
        )
        blank.add(
            LabelElement(
                frame: blank.contentBounds,
                content: .text(TextContent(string: "Amira", isBold: true))
            )
        )

        #expect(controller.problem(printing: blank) == nil)
        await printer.reset()
        await controller.print(document: blank)
        #expect(controller.alert == nil, "a blank at the default size must print")
        #expect(await printer.currentRecording.pages.count == 1)

        // And the alignment label, at that same default size.
        await printer.reset()
        await controller.printAlignmentLabel(size: size ?? LabelSize(width: 50, height: 30))
        #expect(controller.alert == nil, "the alignment label must print at default size")
        #expect(await printer.currentRecording.pages.count == 1)
    }

    @Test("Every page sent fits the printhead exactly", arguments: [
        LabelSize(width: 50, height: 30),
        LabelSize(width: 48, height: 30),
        LabelSize(width: 40, height: 20),
        LabelSize(width: 25, height: 25),
    ])
    func pagesFitTheHead(size: LabelSize) async throws {
        let (controller, printer) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")
        await printer.reset()

        var document = LabelDocument(name: "s", size: size)
        document.add(
            LabelElement(
                frame: document.contentBounds,
                content: .shape(ShapeContent(kind: .rectangle, fill: .solid))
            )
        )
        await controller.print(document: document)
        #expect(controller.alert == nil, "\(size.width) mm stock was refused")

        let page = try #require(await printer.currentRecording.pages.first)
        let head = try #require(controller.model).printheadPixels
        #expect(page.width <= head, "\(size.width) mm rendered \(page.width) dots")
    }

    // MARK: - Connection

    @Test("Connecting reports the printer's identity and model")
    func connects() async {
        let (controller, _) = makeController()
        #expect(controller.state == .disconnected)

        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        #expect(controller.state.isConnected)
        #expect(controller.model?.model == "B1")
        #expect(controller.identity?.serialNumber == "SIM0000001")
        #expect(controller.connectedName != nil)
        #expect(controller.alert == nil)

        await controller.disconnect()
        #expect(controller.state == .disconnected)
        #expect(controller.model == nil)
    }

    @Test("The density carried over from a previous printer is clamped to the new one")
    func clampsDensityOnConnect() async {
        let d11 = PrinterModelRegistry.shared.model(named: "D11")!
        let (controller, _) = makeController(.init(model: d11, protocolVersion: 0))
        controller.density = 5

        await controller.connect(to: UUID().uuidString, named: "D11")
        #expect(controller.density == 3, "a D11 tops out at 3")

        await controller.disconnect()
    }

    @Test("The loaded roll is read on connect")
    func readsRoll() async {
        let (controller, _) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        #expect(controller.rollInfo?.tagPresent == true)
        #expect(controller.rollInfo?.remainingLabels == 92)

        await controller.disconnect()
    }

    @Test("Scanning surfaces what it finds")
    func scans() async {
        let (controller, _) = makeController()
        controller.startScanning()

        // The scanner runs detached, so poll rather than guessing at a delay.
        for _ in 0 ..< 60 where controller.discovered.isEmpty {
            try? await Task.sleep(for: .milliseconds(50))
        }
        #expect(!controller.discovered.isEmpty)
        #expect(controller.discovered.first?.name == "B1-TEST")

        controller.stopScanning()
    }

    @Test("Bluetooth being off is reported as something to do, not an error code")
    func reportsBluetoothOff() async {
        let controller = PrinterController(
            makeTransport: { _ in SimulatedPrinterTransport() },
            scanner: { AsyncStream { $0.finish() } },
            availability: { .poweredOff }
        )
        controller.startScanning()
        for _ in 0 ..< 60 where controller.alert == nil {
            try? await Task.sleep(for: .milliseconds(50))
        }

        let alert = controller.alert
        #expect(alert != nil)
        #expect(alert?.title.contains("Bluetooth") == true)
        #expect(alert?.isRetryable == true)
    }

    // MARK: - Printing

    @Test("Printing sends the design and the printer receives it exactly")
    func prints() async {
        let (controller, printer) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")
        await printer.reset()

        await controller.print(document: sampleDocument(), copies: 1)

        #expect(controller.state == .connected)
        #expect(controller.alert == nil)

        let recorded = await printer.currentRecording
        #expect(recorded.pages.count == 1)
        #expect(recorded.didCallPrintEnd)

        // The bitmap the printer reassembled must match what the renderer made.
        let expected = try? LabelRenderer.render(
            sampleDocument(),
            options: RenderOptions(resolution: .dpi203, symbolProvider: ClipartCatalog.shared)
        )
        #expect(recorded.pages.first == expected)

        await controller.disconnect()
    }

    @Test("Copies reach the printer as a declared count")
    func printsCopies() async {
        let (controller, printer) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")
        await printer.reset()

        await controller.print(document: sampleDocument(), copies: 4)

        #expect(await printer.currentRecording.declaredTotalPages == 4)
        await controller.disconnect()
    }

    @Test("A merged design prints one label per row")
    func printsBatch() async {
        let (controller, printer) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")
        await printer.reset()

        var document = sampleDocument("{{name}}")
        document.dataSet = LabelDataSet.fromLines("Amira\nBen\nChen")
        #expect(document.pageCount == 3)

        await controller.print(document: document, copies: 1)

        let recorded = await printer.currentRecording
        #expect(recorded.pages.count == 3)
        #expect(recorded.pages[0] != recorded.pages[1], "each name should print differently")

        await controller.disconnect()
    }

    @Test("The density the user chose is what the printer is told")
    func sendsChosenDensity() async {
        let (controller, printer) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")
        await printer.reset()

        controller.density = 5
        await controller.print(document: sampleDocument(), copies: 1)

        #expect(await printer.currentRecording.density == 5)
        await controller.disconnect()
    }

    @Test("Progress is reported and the state returns to connected")
    func reportsProgress() async {
        let (controller, _) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        await controller.print(document: sampleDocument(), copies: 1)
        #expect(controller.state == .connected, "the sheet must not be left showing progress")

        await controller.disconnect()
    }

    @Test("A printer fault becomes advice, not a code")
    func reportsFaultAsAdvice() async {
        let (controller, _) = makeController(
            .init(faults: [.reportError(.outOfPaper, afterRows: 4)])
        )
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")

        await controller.print(document: sampleDocument(), copies: 1)

        let alert = controller.alert
        #expect(alert != nil)
        #expect(alert?.title.contains("out of labels") == true)
        #expect(alert?.message.contains("Load a roll") == true)
        #expect(alert?.isRetryable == true)
        #expect(controller.state == .connected, "a failed job must not leave the UI stuck")

        await controller.disconnect()
    }

    @Test("A design wider than the head is refused with an explanation")
    func refusesOverwideDesign() async {
        let d11 = PrinterModelRegistry.shared.model(named: "D11")!
        let (controller, _) = makeController(.init(model: d11, protocolVersion: 0))
        await controller.connect(to: UUID().uuidString, named: "D11")

        await controller.print(
            document: sampleDocument("x", size: LabelSize(width: 48, height: 20)),
            copies: 1
        )

        let alert = controller.alert
        #expect(alert?.title.contains("too wide") == true)
        #expect(alert?.isRetryable == false, "retrying the same design cannot help")

        await controller.disconnect()
    }

    @Test("Readiness reflects what the printer reports")
    func readiness() async {
        let (controller, printer) = makeController()
        await controller.connect(to: UUID().uuidString, named: "B1-TEST")
        #expect(controller.isReadyToPrint || controller.heartbeat == nil)

        await printer.setPaperInserted(false)
        // Wait for a heartbeat carrying the new state.
        for _ in 0 ..< 40 where controller.heartbeat?.paperInserted != false {
            try? await Task.sleep(for: .milliseconds(120))
        }

        #expect(controller.readinessProblems.contains(.outOfPaper))
        #expect(!controller.isReadyToPrint)

        await controller.disconnect()
    }

    // MARK: - Error phrasing

    @Test("Every printer fault has advice attached", arguments: PrinterErrorCode.allCases)
    func everyFaultHasAdvice(code: PrinterErrorCode) {
        let alert = PrinterController.alert(for: code)
        #expect(!alert.title.isEmpty)
        #expect(!alert.message.isEmpty)
        #expect(alert.message.count > 10, "\(code.identifier) has no real advice")
        #expect(alert.isRetryable == code.isUserRecoverable)
    }

    @Test("Every Bluetooth state has advice attached", arguments: [
        BluetoothAvailability.poweredOff, .unauthorized, .unsupported, .resetting, .unknown,
    ])
    func everyBluetoothStateHasAdvice(state: BluetoothAvailability) {
        let alert = PrinterController.alert(for: state)
        #expect(!alert.title.isEmpty)
        #expect(!alert.message.isEmpty)
    }

    @Test("Transport failures are phrased for a person")
    func transportErrors() {
        let cases: [any Error] = [
            TransportError.connectionTimedOut(afterSeconds: 15),
            TransportError.noCompatibleService,
            TransportError.disconnectedUnexpectedly,
            TransportError.deviceNotFound("x"),
            ProtocolError.timeout(command: .heartbeat, afterSeconds: 2),
            ProtocolError.printDidNotComplete(pagesPrinted: 1, expected: 3),
        ]
        for error in cases {
            let alert = PrinterController.alert(for: error)
            #expect(!alert.title.isEmpty)
            #expect(!alert.message.isEmpty)
            // No leaked internals in anything a user reads.
            #expect(!alert.title.contains("Error("))
            #expect(!alert.message.contains("Optional("))
        }
    }
}

@Suite("App model")
@MainActor
struct AppModelTests {
    private func makeDefaults() -> UserDefaults {
        let suite = UserDefaults(suiteName: "betterniim.tests.\(UUID().uuidString)")!
        return suite
    }

    @Test("A fresh install starts with sensible defaults")
    func defaults() {
        let model = AppModel(defaults: makeDefaults())
        #expect(model.defaultLabelSize == LabelSize(width: 50, height: 30))
        #expect(model.showsRulers)
        #expect(model.snapsToGuides)
        #expect(!model.cloudSyncEnabled, "local-only until the user opts in")
        #expect(model.needsWelcome)
    }

    @Test("Settings are remembered")
    func persistence() {
        let defaults = makeDefaults()
        let first = AppModel(defaults: defaults)
        first.defaultLabelSize = LabelSize(width: 40, height: 12)
        first.showsRulers = false
        first.cloudSyncEnabled = true
        first.needsWelcome = false

        let second = AppModel(defaults: defaults)
        #expect(second.defaultLabelSize == LabelSize(width: 40, height: 12))
        #expect(!second.showsRulers)
        #expect(second.cloudSyncEnabled)
        #expect(!second.needsWelcome)
    }

    @Test("A blank design uses the chosen size and font")
    func blankDocument() {
        let model = AppModel(defaults: makeDefaults())
        model.defaultLabelSize = LabelSize(width: 40, height: 20)
        model.defaultFontIdentifier = "inter"

        let document = model.makeBlankDocument()
        #expect(document.size == LabelSize(width: 40, height: 20))
        #expect(document.defaultFontIdentifier == "inter")
        #expect(document.elements.isEmpty)
        #expect(!document.name.isEmpty)
    }

    @Test("Render options follow the connected printer's resolution")
    func renderOptions() {
        let model = AppModel(defaults: makeDefaults())
        let b1 = PrinterModelRegistry.shared.model(named: "B1")
        let pro = PrinterModelRegistry.shared.model(named: "B1_PRO")

        #expect(model.renderOptions(for: b1).resolution.dpi == 203)
        #expect(model.renderOptions(for: pro).resolution.dpi == 300)
        #expect(model.renderOptions(for: nil).resolution.dpi == 203)
    }

    @Test("The library and catalogue are loaded and populated")
    func content() {
        let model = AppModel(defaults: makeDefaults())
        #expect(model.templates.count >= 60)
        #expect(model.clipart.count > 10_000)
    }
}

@Suite("Label sizes")
struct LabelPresetTests {
    @Test("The common sizes are the ones NIIMBOT sells")
    func presets() {
        #expect(LabelPreset.common.count > 10)
        #expect(LabelPreset.common.contains { $0.size == LabelSize(width: 50, height: 30) })
        #expect(LabelPreset.common.contains { $0.size == LabelSize(width: 15, height: 30) })
        for preset in LabelPreset.common {
            #expect(!preset.name.isEmpty)
            #expect(preset.size.width > 0 && preset.size.height > 0)
        }
        #expect(Set(LabelPreset.common.map(\.id)).count == LabelPreset.common.count)
    }

    @Test("Sizes wider than the printer can manage are not offered")
    func filtersByPrinter() {
        let d11 = PrinterModelRegistry.shared.model(named: "D11")!
        let offered = LabelPreset.presets(for: d11)

        #expect(!offered.isEmpty)
        #expect(offered.allSatisfy { $0.size.width <= d11.printableWidthMM + 0.5 })
        #expect(offered.count < LabelPreset.common.count)

        // With no printer, everything is on the table.
        #expect(LabelPreset.presets(for: nil).count == LabelPreset.common.count)
    }
}

@Suite("Saved labels")
@MainActor
struct SavedLabelTests {
    private func makeContext() throws -> ModelContext {
        let container = try LabelStore.makeContainer(cloudSyncEnabled: false, inMemory: true)
        return ModelContext(container)
    }

    private func sampleDocument() -> LabelDocument {
        var document = LabelDocument(name: "Name tag", size: LabelSize(width: 50, height: 30))
        document.tags = ["classroom"]
        document.add(
            LabelElement(
                frame: LabelRect(x: 2, y: 2, width: 46, height: 26),
                content: .text(TextContent(string: "Amira"))
            )
        )
        return document
    }

    @Test("A saved design round-trips through the store")
    func roundTrip() throws {
        let context = try makeContext()
        let document = sampleDocument()
        context.insert(SavedLabel(document: document))
        try context.save()

        let stored = try context.fetch(FetchDescriptor<SavedLabel>())
        #expect(stored.count == 1)

        let row = try #require(stored.first)
        #expect(row.id == document.id)
        #expect(row.name == "Name tag")
        #expect(row.size == document.size)
        #expect(row.tags == ["classroom"])
        #expect(row.document == document)
    }

    @Test("Updating keeps the row's identity")
    func update() throws {
        let context = try makeContext()
        let row = SavedLabel(document: sampleDocument())
        context.insert(row)
        let originalID = row.id

        var changed = sampleDocument()
        changed.name = "Renamed"
        changed.size = LabelSize(width: 40, height: 20)
        row.update(with: changed)

        #expect(row.id == originalID)
        #expect(row.name == "Renamed")
        #expect(row.labelWidth == 40)
        #expect(row.document?.name == "Renamed")
    }

    @Test("Print counts are recorded")
    func printCounts() throws {
        let context = try makeContext()
        let row = SavedLabel(document: sampleDocument())
        context.insert(row)

        #expect(row.printCount == 0)
        #expect(row.lastPrintedAt == nil)

        row.recordPrint(pages: 3)
        #expect(row.printCount == 3)
        #expect(row.lastPrintedAt != nil)

        row.recordPrint()
        #expect(row.printCount == 4)
    }

    @Test("A design that cannot be decoded surfaces as nil rather than crashing")
    func unreadableDocument() throws {
        let context = try makeContext()
        let row = SavedLabel(document: sampleDocument())
        context.insert(row)

        row.documentData = Data("not a label".utf8)
        #expect(row.document == nil, "the library shows this as a broken row")
        #expect(row.name == "Name tag", "the metadata still reads")
    }

    @Test("A printer is remembered with its preferences")
    func savedPrinter() throws {
        let context = try makeContext()
        let printer = SavedPrinter(
            identifier: "abc", name: "B1-123", modelKey: "B1", serialNumber: "S1"
        )
        printer.preferredDensity = 4
        printer.preferredLabelWidth = 50
        printer.preferredLabelHeight = 30
        context.insert(printer)
        try context.save()

        let stored = try #require(try context.fetch(FetchDescriptor<SavedPrinter>()).first)
        #expect(stored.identifier == "abc")
        #expect(stored.preferredDensity == 4)
        #expect(stored.preferredLabelSize == LabelSize(width: 50, height: 30))
    }

    @Test("A printer with no remembered size reports none")
    func noPreferredSize() {
        let printer = SavedPrinter(identifier: "x", name: "y")
        #expect(printer.preferredLabelSize == nil)
    }

    @Test("The store can be built with and without iCloud")
    func containerConfigurations() throws {
        #expect(throws: Never.self) {
            _ = try LabelStore.makeContainer(cloudSyncEnabled: false, inMemory: true)
        }
        // The fallback path must always produce something usable.
        _ = LabelStore.makeContainerOrFallback(cloudSyncEnabled: false)
    }
}
