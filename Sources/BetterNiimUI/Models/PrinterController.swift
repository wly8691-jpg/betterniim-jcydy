import Foundation
import LabelKit
import NiimbotKit
import NiimbotTransport
import Observation
import StencilKit
import SwiftUI

/// How far a print run has got, for the UI.
public struct PrintRunProgress: Hashable, Sendable {
    public var page: Int
    public var totalPages: Int
    public var fraction: Double
    public var printProgress: Int
    public var feedProgress: Int

    public init(
        page: Int = 0,
        totalPages: Int = 0,
        fraction: Double = 0,
        printProgress: Int = 0,
        feedProgress: Int = 0
    ) {
        self.page = page
        self.totalPages = totalPages
        self.fraction = fraction
        self.printProgress = printProgress
        self.feedProgress = feedProgress
    }
}

/// What the app is doing with a printer right now.
public enum PrinterConnectionState: Hashable, Sendable {
    case disconnected
    case scanning
    case connecting(String)
    case connected
    case printing(PrintRunProgress)

    public var isBusy: Bool {
        switch self {
        case .connecting, .printing: true
        default: false
        }
    }

    public var isConnected: Bool {
        switch self {
        case .connected, .printing: true
        default: false
        }
    }
}

/// Something the user needs to know, phrased as what to do about it.
public struct PrinterAlert: Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var title: String
    public var message: String
    /// Whether offering "Try again" makes sense.
    public var isRetryable: Bool

    public init(title: String, message: String, isRetryable: Bool) {
        self.title = title
        self.message = message
        self.isRetryable = isRetryable
    }
}

/// Owns the connection to a printer and everything the UI shows about it.
///
/// One controller for the whole app: a printer accepts one connection, and
/// having two screens each hold their own session is how a print job ends up
/// interleaved with a status poll and comes out corrupt.
@Observable
@MainActor
public final class PrinterController {
    public private(set) var state: PrinterConnectionState = .disconnected
    public private(set) var discovered: [DiscoveredPrinter] = []
    public private(set) var identity: PrinterIdentity?
    public private(set) var model: PrinterModelInfo?
    public private(set) var heartbeat: HeartbeatData?
    public private(set) var rollInfo: RFIDInfo?

    /// The stock size of the loaded roll, when it can be worked out.
    ///
    /// Two routes, neither of which contacts anyone: some rolls put the size in
    /// their barcode, and any roll that has been printed on before is
    /// remembered. See ``RollSizeMemory`` for why there is no third route.
    public var detectedLabelSize: LabelSize? {
        guard let roll = rollInfo, roll.tagPresent else { return nil }
        if let printed = roll.labelSizeMillimetres {
            return LabelSize(width: printed.width, height: printed.height)
        }
        return rollSizes.size(forBarcode: roll.barcode)
    }

    /// The stock this printer ships with, per the vendor's published specs.
    ///
    /// The fallback when the loaded roll is unfamiliar: a B1 is sold with
    /// 50 × 30, so that is a better guess than anything the app could invent.
    public var defaultStockSize: LabelSize? {
        model?.defaultLabelSizeMM.map { LabelSize(width: $0.width, height: $0.height) }
    }

    /// Record what is loaded, so new labels start at the right size next time.
    public func rememberLoadedStock(_ size: LabelSize) {
        guard let barcode = rollInfo?.barcode, !barcode.isEmpty else { return }
        rollSizes.remember(size, forBarcode: barcode)
    }

    /// The widest label this printer can put ink on, in millimetres.
    public var printableWidthMM: Double? { model?.printableWidthMM }
    public private(set) var bluetooth: BluetoothAvailability = .unknown
    public private(set) var connectedName: String?
    public private(set) var connectedIdentifier: String?
    /// Link quality counters, shown in diagnostics.
    public private(set) var droppedBytes = 0
    public private(set) var corruptPackets = 0

    public var alert: PrinterAlert?

    /// Print settings the user has chosen, remembered for the session.
    public var density: Int = 3
    public var labelType: LabelType = .withGaps
    public var copies: Int = 1

    /// How far down the label to nudge the design, in millimetres.
    ///
    /// Remembered per printer, because it is a property of that machine and the
    /// stock in it rather than of the design. Measured with the alignment label
    /// from the Printer screen: whatever is missing from the top of that label
    /// is the number to put here.
    public var verticalOffsetMM: Double {
        get { clampedVerticalOffsetMM }
        set {
            // Clamping in a `didSet` reads better but recurses until the stack
            // gives out: `@Observable` rewrites a stored property into a
            // computed one, so the suppression that stops a plain `var`'s
            // `didSet` from re-entering on self-assignment no longer applies.
            let clamped = min(
                max(newValue, -CalibrationLabel.maximumOffsetMM),
                CalibrationLabel.maximumOffsetMM
            )
            clampedVerticalOffsetMM = clamped
            guard let connectedIdentifier else { return }
            UserDefaults.standard.set(
                clamped, forKey: Self.offsetKey(for: connectedIdentifier)
            )
        }
    }

    private var clampedVerticalOffsetMM: Double = 0

    /// Fine horizontal alignment for the connected printer, in millimetres.
    public var horizontalOffsetMM: Double {
        get { clampedHorizontalOffsetMM }
        set {
            let clamped = min(
                max(newValue, -CalibrationLabel.maximumOffsetMM),
                CalibrationLabel.maximumOffsetMM
            )
            clampedHorizontalOffsetMM = clamped
            guard let connectedIdentifier else { return }
            UserDefaults.standard.set(
                clamped, forKey: Self.horizontalOffsetKey(for: connectedIdentifier)
            )
        }
    }

    private var clampedHorizontalOffsetMM: Double = 0

    static func horizontalOffsetKey(for identifier: String) -> String {
        "betterniim.horizontalOffset.\(identifier)"
    }

    static func offsetKey(for identifier: String) -> String {
        "betterniim.verticalOffset.\(identifier)"
    }

    private let rollSizes: RollSizeMemory
    private var session: PrinterSession?
    private var eventTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var printTask: Task<Void, Never>?

    /// Injected so tests can drive the controller with a simulated printer.
    private let makeTransport: @Sendable (String) async throws -> any PrinterTransport
    private let scanner: @Sendable () -> AsyncStream<DiscoveredPrinter>
    private let availability: @Sendable () async -> BluetoothAvailability

    public init(
        makeTransport: (@Sendable (String) async throws -> any PrinterTransport)? = nil,
        scanner: (@Sendable () -> AsyncStream<DiscoveredPrinter>)? = nil,
        availability: (@Sendable () async -> BluetoothAvailability)? = nil,
        defaults: UserDefaults = .standard
    ) {
        rollSizes = RollSizeMemory(defaults: defaults)
        self.makeTransport = makeTransport ?? { identifier in
            guard let uuid = UUID(uuidString: identifier) else {
                throw TransportError.deviceNotFound(identifier)
            }
            return try await BLEPrinterTransport.locate(peripheralID: uuid)
        }
        self.scanner = scanner ?? { BluetoothStack.shared.scan() }
        self.availability = availability ?? { await BluetoothStack.shared.waitUntilReady() }
    }

    // MARK: - Discovery

    /// Start looking for printers. Safe to call repeatedly.
    public func startScanning() {
        guard scanTask == nil else { return }
        state = .scanning

        scanTask = Task { [weak self] in
            guard let self else { return }
            let readiness = await availability()
            bluetooth = readiness

            guard readiness.isUsable else {
                state = .disconnected
                alert = Self.alert(for: readiness)
                scanTask = nil
                return
            }

            for await printer in scanner() {
                guard !Task.isCancelled else { break }
                if let index = discovered.firstIndex(where: { $0.id == printer.id }) {
                    discovered[index] = printer
                } else {
                    discovered.append(printer)
                }
                // Strongest signal first: the printer on the desk should be at
                // the top, not the one in the next classroom.
                discovered.sort { $0.rssi > $1.rssi }
            }
            scanTask = nil
        }
    }

    public func stopScanning() {
        scanTask?.cancel()
        scanTask = nil
        BluetoothStack.shared.stopScanning()
        if case .scanning = state { state = .disconnected }
    }

    // MARK: - Connection

    public func connect(to identifier: String, named name: String) async {
        guard !state.isBusy else { return }
        stopScanning()
        state = .connecting(name)

        do {
            let transport = try await makeTransport(identifier)
            let session = PrinterSession(transport: transport)
            self.session = session

            let identity = try await session.open()
            self.identity = identity
            model = await session.model
            connectedName = await session.transportName
            connectedIdentifier = identifier
            density = model.map { $0.clampDensity(density) } ?? density
            verticalOffsetMM = UserDefaults.standard.double(
                forKey: Self.offsetKey(for: identifier)
            )
            horizontalOffsetMM = UserDefaults.standard.double(
                forKey: Self.horizontalOffsetKey(for: identifier)
            )
            if let reported = identity.labelType, reported != .invalid {
                labelType = reported
            }

            observeEvents(from: session)
            await session.startHeartbeat(interval: .seconds(2))
            rollInfo = try? await session.readRFID()

            // The roll's own tag outranks the printer's last-used setting: it
            // is the only source that knows what is physically loaded.
            if let reported = rollInfo?.consumableType, reported != .invalid {
                labelType = reported
            }
            state = .connected
        } catch {
            session = nil
            state = .disconnected
            alert = Self.alert(for: error)
        }
    }

    public func disconnect() async {
        printTask?.cancel()
        eventTask?.cancel()
        eventTask = nil
        await session?.close()
        session = nil
        identity = nil
        model = nil
        heartbeat = nil
        rollInfo = nil
        connectedName = nil
        connectedIdentifier = nil
        state = .disconnected
    }

    private func observeEvents(from session: PrinterSession) {
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            for await event in await session.events() {
                guard let self else { return }
                switch event {
                case let .heartbeat(data):
                    heartbeat = data
                case let .progress(progress):
                    if case .printing = state {
                        state = .printing(
                            PrintRunProgress(
                                page: progress.page,
                                totalPages: progress.totalPages,
                                fraction: progress.fraction,
                                printProgress: progress.printProgress,
                                feedProgress: progress.feedProgress
                            )
                        )
                    }
                case let .linkQuality(dropped, corrupt):
                    droppedBytes = dropped
                    corruptPackets = corrupt
                case .disconnected:
                    if state.isConnected { await handleUnexpectedDisconnect() }
                default:
                    break
                }
            }
        }
    }

    private func handleUnexpectedDisconnect() async {
        await disconnect()
        alert = PrinterAlert(
            title: String(localized: "The printer disconnected", bundle: .module),
            message: String(
                localized: "Check it is switched on and within range, then connect again.",
                bundle: .module
            ),
            isRetryable: true
        )
    }

    // MARK: - Printing

    /// Whether the printer is in a state where a job would succeed.
    public var readinessProblems: [PrinterErrorCode] {
        heartbeat?.blockingConditions ?? []
    }

    public var isReadyToPrint: Bool {
        state.isConnected && readinessProblems.isEmpty
    }

    /// How this printer's pages are rendered.
    ///
    /// Every print path goes through here. They used to build their own
    /// options, and the alignment label's copy left out the printable window,
    /// so the one label most likely to be printed at the printer's own default
    /// size was the one that came back "too wide to print".
    private func renderOptions(
        for model: PrinterModelInfo,
        applyingOffsets: Bool = true
    ) -> RenderOptions {
        RenderOptions(
            resolution: Resolution(dpi: model.dpi),
            symbolProvider: StencilProvider.shared,
            verticalOffsetMM: applyingOffsets ? verticalOffsetMM : 0,
            horizontalOffsetMM: applyingOffsets ? horizontalOffsetMM : 0,
            printableWidthMM: model.printableWidthMM,
            printAlignment: model.printAlignment
        )
    }

    /// Why this design cannot be printed right now, if it cannot.
    ///
    /// The Print button and `print(document:)` both ask this, so the button can
    /// never be enabled for something that will then fail silently.
    public func problem(printing document: LabelDocument) -> PrinterAlert? {
        guard state.isConnected, let model else {
            return PrinterAlert(
                title: String(localized: "No printer connected", bundle: .module),
                message: String(
                    localized: "Connect a printer to print this label.",
                    bundle: .module
                ),
                isRetryable: false
            )
        }

        // Refused rather than printed literally: a label reading "{{name}}" has
        // cost a teacher a label and taught them nothing.
        let unresolved = document.unresolvedMarkers()
        if !unresolved.isEmpty {
            return PrinterAlert(
                title: String(localized: "This label still has blanks on it", bundle: .module),
                message: String(
                    localized: """
                    \(unresolved.sorted().map { "{{\($0)}}" }.joined(separator: ", ")) would \
                    print exactly like that. Fill the field in, or paste a list under \
                    Print a list.
                    """,
                    bundle: .module
                ),
                isRetryable: false
            )
        }

        // Deliberately not refused for being wider than the printhead. NIIMBOT
        // sell 50 mm stock for a 48 mm head and ship the B1 with exactly that,
        // so the common case is a label that is correctly sized and partly out
        // of reach; the renderer crops to the printable window instead. What is
        // still refused is a design too large to raster at all.
        let area = model.dots(fromMillimetres: document.size.width)
            * model.dots(fromMillimetres: document.size.height)
        if area > LabelRenderer.maximumDots {
            return PrinterAlert(
                title: String(localized: "This label is too wide to print", bundle: .module),
                message: String(
                    localized: "This design needs a bigger label to stay readable.",
                    bundle: .module
                ),
                isRetryable: false
            )
        }

        if let problem = readinessProblems.first {
            return Self.alert(for: problem)
        }
        return nil
    }

    /// Render and print a design.
    ///
    /// Rendering happens off the main actor: a batch of thirty labels at 300 dpi
    /// is real work, and doing it inline would drop frames on the progress sheet
    /// that is meant to be reassuring the user.
    public func print(document: LabelDocument, copies: Int? = nil) async {
        guard !state.isBusy else { return }

        // Every reason not to print is reported. A Print button that quietly
        // does nothing is worse than one that explains itself: the teacher is
        // left tapping it again in front of a class.
        if let problem = problem(printing: document) {
            alert = problem
            return
        }
        guard let session, let model else { return }

        let requestedCopies = max(1, copies ?? self.copies)
        state = .printing(PrintRunProgress(page: 1, totalPages: document.pageCount * requestedCopies))

        let renderOptions = renderOptions(for: model)
        let direction = model.printDirection
        let options = PrintOptions(labelType: labelType, density: model.clampDensity(density))

        do {
            let pages = try await Task.detached(priority: .userInitiated) {
                try LabelRenderer.renderPages(document, options: renderOptions)
                    .map { PrintPage(image: ImageEncoder.encode($0, direction: direction), copies: requestedCopies) }
            }.value

            try await session.print(pages: pages, options: options)
            // It printed, so this is what is loaded. Learned rather than asked:
            // a dialog on every unfamiliar roll would be worse than the problem.
            rememberLoadedStock(document.size)
            state = .connected
        } catch is CancellationError {
            state = .connected
        } catch {
            state = .connected
            alert = Self.alert(for: error)
        }
    }

    public func cancelPrint() async {
        await session?.cancelPrint()
    }

    /// Feed and re-measure the gap between labels.
    public func calibrate() async {
        guard let session, !state.isBusy else { return }
        do {
            try await session.calibrateLabelPosition()
        } catch {
            alert = Self.alert(for: error)
        }
    }

    /// Print the label used to measure vertical alignment.
    ///
    /// Deliberately printed with no offset applied, whatever is currently set:
    /// the point is to measure where the printer actually lands.
    public func printAlignmentLabel(size: LabelSize) async {
        guard let session, let model, !state.isBusy else { return }
        state = .printing(PrintRunProgress(page: 1, totalPages: 1))

        let document = CalibrationLabel.makeDocument(size: size)
        // No offsets: the point of this label is to measure where the printer
        // actually lands. The printable window still applies -- it is physical,
        // not a correction.
        let renderOptions = renderOptions(for: model, applyingOffsets: false)
        let direction = model.printDirection
        let options = PrintOptions(labelType: labelType, density: model.clampDensity(density))

        do {
            let bitmap = try await Task.detached(priority: .userInitiated) {
                try LabelRenderer.render(document, options: renderOptions)
            }.value
            try await session.print(
                pages: [PrintPage(image: ImageEncoder.encode(bitmap, direction: direction))],
                options: options
            )
            state = .connected
        } catch {
            state = .connected
            alert = Self.alert(for: error)
        }
    }

    public func printTestPage() async {
        guard let session, !state.isBusy else { return }
        do {
            try await session.printTestPage()
        } catch {
            alert = Self.alert(for: error)
        }
    }

    public func refreshRoll() async {
        guard let session else { return }
        rollInfo = try? await session.readRFID()
    }

    // MARK: - Error presentation

    /// Turn an error into something a teacher can act on.
    ///
    /// Every message names what to do, not what went wrong internally. "Print
    /// error 2" helps nobody; "Load a roll of labels and try again" does.
    static func alert(for error: any Error) -> PrinterAlert {
        if let protocolError = error as? ProtocolError {
            switch protocolError {
            case let .printerReported(code):
                return alert(for: code)
            case .timeout:
                return PrinterAlert(
                    title: String(localized: "The printer stopped responding", bundle: .module),
                    message: String(
                        localized: "Check it is switched on and close by, then try again.",
                        bundle: .module
                    ),
                    isRetryable: true
                )
            case let .imageTooWide(columns, head):
                return PrinterAlert(
                    title: String(localized: "This label is too wide to print", bundle: .module),
                    message: String(
                        localized: """
                        The design is \(columns) dots across and this printer can \
                        print \(head). Make the label narrower and try again.
                        """,
                        bundle: .module
                    ),
                    isRetryable: false
                )
            case .printDidNotComplete:
                return PrinterAlert(
                    title: String(localized: "The print did not finish", bundle: .module),
                    message: String(
                        localized: "Check the paper is feeding freely, then try again.",
                        bundle: .module
                    ),
                    isRetryable: true
                )
            default:
                break
            }
        }

        if let transportError = error as? TransportError {
            switch transportError {
            case let .bluetoothUnavailable(availability):
                return alert(for: availability)
            case .noCompatibleService:
                return PrinterAlert(
                    title: String(localized: "That is not a NIIMBOT printer", bundle: .module),
                    message: String(
                        localized: "This device does not speak the printer protocol.",
                        bundle: .module
                    ),
                    isRetryable: false
                )
            case .connectionTimedOut, .connectionFailed, .deviceNotFound:
                return PrinterAlert(
                    title: String(localized: "Could not connect", bundle: .module),
                    message: String(
                        localized: """
                        Make sure the printer is switched on, close by, and not \
                        connected to another app or phone.
                        """,
                        bundle: .module
                    ),
                    isRetryable: true
                )
            case .disconnectedUnexpectedly, .notConnected:
                return PrinterAlert(
                    title: String(localized: "The printer disconnected", bundle: .module),
                    message: String(localized: "Connect again to carry on.", bundle: .module),
                    isRetryable: true
                )
            case .writeFailed:
                break
            }
        }

        return PrinterAlert(
            title: String(localized: "Something went wrong", bundle: .module),
            message: String(describing: error),
            isRetryable: true
        )
    }

    static func alert(for availability: BluetoothAvailability) -> PrinterAlert {
        switch availability {
        case .poweredOff:
            PrinterAlert(
                title: String(localized: "Bluetooth is off", bundle: .module),
                message: String(
                    localized: "Turn Bluetooth on to find your printer.", bundle: .module
                ),
                isRetryable: true
            )
        case .unauthorized:
            PrinterAlert(
                title: String(localized: "BetterNiim needs Bluetooth", bundle: .module),
                message: String(
                    localized: """
                    Allow Bluetooth for BetterNiim in Settings. It is used only to \
                    talk to your printer.
                    """,
                    bundle: .module
                ),
                isRetryable: false
            )
        case .unsupported:
            PrinterAlert(
                title: String(localized: "No Bluetooth on this device", bundle: .module),
                message: String(
                    localized: "You can still design and export labels here.", bundle: .module
                ),
                isRetryable: false
            )
        default:
            PrinterAlert(
                title: String(localized: "Bluetooth is not ready", bundle: .module),
                message: String(localized: "Try again in a moment.", bundle: .module),
                isRetryable: true
            )
        }
    }

    /// What the user should do about a fault the printer reported.
    static func alert(for code: PrinterErrorCode) -> PrinterAlert {
        let (title, message): (String, String) = switch code {
        case .coverOpen:
            (
                String(localized: "The printer lid is open", bundle: .module),
                String(localized: "Close the lid and try again.", bundle: .module)
            )
        case .outOfPaper, .paperOutException, .checkPaper:
            (
                String(localized: "The printer is out of labels", bundle: .module),
                String(localized: "Load a roll of labels and try again.", bundle: .module)
            )
        case .lowBattery, .batteryException:
            (
                String(localized: "The printer battery is low", bundle: .module),
                String(localized: "Charge it, then try again.", bundle: .module)
            )
        case .overheat:
            (
                String(localized: "The print head is too hot", bundle: .module),
                String(
                    localized: "Give it a minute to cool down. Printing at a lower darkness helps.",
                    bundle: .module
                )
            )
        case .temperatureLow:
            (
                String(localized: "The printer is too cold", bundle: .module),
                String(localized: "Let it warm up to room temperature first.", bundle: .module)
            )
        case .printerBusy:
            (
                String(localized: "The printer is busy", bundle: .module),
                String(localized: "Wait for the current label to finish.", bundle: .module)
            )
        case .wrongPaper, .labelMaterialError, .labelMaterialNotSupported:
            (
                String(localized: "The loaded labels do not match", bundle: .module),
                String(
                    localized: "Check the label type in print settings matches the roll.",
                    bundle: .module
                )
            )
        case .noRibbon, .wrongRibbon, .usedRibbon, .nonDedicatedRibbon:
            (
                String(localized: "There is a problem with the ribbon", bundle: .module),
                String(localized: "Check the ribbon is fitted and not used up.", bundle: .module)
            )
        case .printHeadLoose, .noPrintHead:
            (
                String(localized: "The print head is not seated", bundle: .module),
                String(localized: "Open the lid, reseat the head, and close it firmly.", bundle: .module)
            )
        case .userCancelled:
            (
                String(localized: "Printing was cancelled", bundle: .module),
                String(localized: "Nothing was printed.", bundle: .module)
            )
        default:
            (
                String(localized: "The printer reported a problem", bundle: .module),
                String(localized: "Check the printer, then try again.", bundle: .module)
            )
        }
        return PrinterAlert(title: title, message: message, isRetryable: code.isUserRecoverable)
    }
}
