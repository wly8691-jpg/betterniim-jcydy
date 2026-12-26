import Foundation
import NiimbotKit

/// A fault the simulated printer should inject.
public enum SimulatedFault: Hashable, Sendable {
    /// Report a printer error once the given number of bitmap rows have arrived.
    case reportError(PrinterErrorCode, afterRows: Int)
    /// Never answer this command, to exercise the timeout path.
    case silentTo(RequestCommand)
    /// Answer this command with `notSupported`.
    case unsupported(RequestCommand)
    /// Drop the connection once the given number of packets have arrived.
    case disconnect(afterPackets: Int)
    /// Corrupt the checksum of every nth response.
    case corruptEveryNthResponse(Int)
}

/// A NIIMBOT printer implemented in-process, at the byte level.
///
/// This is not a stub. It parses the same frames the firmware does, answers
/// with the same command bytes and payload shapes, and reassembles the bitmap
/// rows into the page it was asked to print. A test can therefore print a
/// document and assert that what the printer *received* matches what the
/// renderer produced — which is the only way to catch an encoding bug without
/// spending a label on it.
///
/// It also misbehaves on request: fragmenting its replies the way BLE does,
/// dropping packets, reporting out of paper mid-page, or going quiet.
public actor SimulatedPrinter {
    public struct Configuration: Sendable {
        public var model: PrinterModelInfo
        public var protocolVersion: Int
        public var serialNumber: String
        public var bluetoothAddress: [UInt8]
        public var softwareVersion: (UInt8, UInt8)
        public var hardwareVersion: (UInt8, UInt8)
        public var batteryLevel: BatteryChargeLevel
        public var lidClosed: Bool
        public var paperInserted: Bool
        public var labelType: LabelType
        public var rfid: RFIDInfo?
        /// Bytes per simulated BLE notification. Twenty is the default MTU.
        public var chunkSize: Int
        /// Status polls needed before a page is reported finished.
        public var pollsPerPage: Int
        public var faults: [SimulatedFault]

        public init(
            model: PrinterModelInfo = PrinterModelRegistry.shared.model(named: "B1")
                ?? .generic(id: 4096),
            protocolVersion: Int = 3,
            serialNumber: String = "SIM0000001",
            bluetoothAddress: [UInt8] = [0x01, 0x02, 0x03, 0x04, 0x05, 0x06],
            softwareVersion: (UInt8, UInt8) = (5, 22),
            hardwareVersion: (UInt8, UInt8) = (5, 10),
            batteryLevel: BatteryChargeLevel = .half,
            lidClosed: Bool = true,
            paperInserted: Bool = true,
            labelType: LabelType = .withGaps,
            rfid: RFIDInfo? = RFIDInfo(
                tagPresent: true,
                uuid: "881dc2243c131080",
                barcode: "061625108",
                serialNumber: "SIMROLL000001",
                totalLabels: 96,
                usedLabels: 4,
                consumableType: .withGaps
            ),
            chunkSize: Int = 20,
            pollsPerPage: Int = 3,
            faults: [SimulatedFault] = []
        ) {
            self.model = model
            self.protocolVersion = protocolVersion
            self.serialNumber = serialNumber
            self.bluetoothAddress = bluetoothAddress
            self.softwareVersion = softwareVersion
            self.hardwareVersion = hardwareVersion
            self.batteryLevel = batteryLevel
            self.lidClosed = lidClosed
            self.paperInserted = paperInserted
            self.labelType = labelType
            self.rfid = rfid
            self.chunkSize = max(1, chunkSize)
            self.pollsPerPage = max(1, pollsPerPage)
            self.faults = faults
        }
    }

    /// What the printer was told to do, for a test to assert against.
    public struct Recording: Sendable {
        /// Every request received, in order.
        public var requests: [NiimbotPacket] = []
        /// Pages reassembled from the bitmap rows.
        public var pages: [MonochromeBitmap] = []
        public var density: Int?
        public var labelType: LabelType?
        /// Copies requested per page, in the order the pages arrived.
        public var copiesPerPage: [Int] = []
        public var declaredTotalPages: Int?
        public var didCallPrintEnd = false
        public var didCallPrintClear = false
        public var checkLines: [Int] = []
        /// Rows sent using the compact indexed encoding.
        public var indexedRowCount = 0
        public var fullRowCount = 0
        public var blankRowCount = 0

        /// Every request's command byte, as names. Readable test assertions.
        public var commandNames: [String] {
            requests.map { $0.requestCommand.map(String.init(describing:)) ?? "unknown" }
        }
    }

    private var configuration: Configuration
    private var parser = PacketStreamParser()
    private var outgoing: AsyncStream<[UInt8]>.Continuation?
    private var isOpen = false

    private var recording = Recording()

    // Page assembly
    private var pageRows: Int = 0
    private var pageColumns: Int = 0
    private var pageCopies: Int = 1
    private var pixels: [Bool] = []
    private var rowsReceived = 0
    private var pagesCompleted = 0
    private var pollsSincePageEnd = 0
    private var packetsReceived = 0
    private var responsesSent = 0
    private var reportedError: PrinterErrorCode?

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    public var currentRecording: Recording { recording }
    public var isConnected: Bool { isOpen }
    public var model: PrinterModelInfo { configuration.model }

    /// Reset everything except the configuration.
    public func reset() {
        parser.reset()
        recording = Recording()
        pageRows = 0
        pageColumns = 0
        pageCopies = 1
        pixels = []
        rowsReceived = 0
        pagesCompleted = 0
        pollsSincePageEnd = 0
        packetsReceived = 0
        responsesSent = 0
        reportedError = nil
    }

    public func setFaults(_ faults: [SimulatedFault]) {
        configuration.faults = faults
    }

    public func setPaperInserted(_ inserted: Bool) {
        configuration.paperInserted = inserted
    }

    public func setLidClosed(_ closed: Bool) {
        configuration.lidClosed = closed
    }

    // MARK: - Transport plumbing

    func open() -> AsyncStream<[UInt8]> {
        let (stream, continuation) = AsyncStream<[UInt8]>.makeStream(
            bufferingPolicy: .bufferingNewest(4096)
        )
        outgoing = continuation
        isOpen = true
        return stream
    }

    func close() {
        isOpen = false
        outgoing?.finish()
        outgoing = nil
    }

    /// Receive bytes from the client.
    func receive(_ bytes: [UInt8]) {
        guard isOpen else { return }

        // The `Connect` command is framed with a leading 0x03, which is not part
        // of a packet; strip it before parsing rather than letting the parser
        // resynchronise past it.
        var input = bytes
        if input.first == 0x03, input.count > 2, input[1] == 0x55, input[2] == 0x55 {
            input.removeFirst()
        }

        for packet in parser.append(input) {
            guard let standard = packet.standard else { continue }
            packetsReceived += 1
            recording.requests.append(standard)
            handle(standard)

            if configuration.faults.contains(where: {
                if case let .disconnect(after) = $0 { return packetsReceived >= after }
                return false
            }) {
                close()
                return
            }
        }
    }

    private func send(_ packet: NiimbotPacket) {
        guard isOpen, let outgoing else { return }
        responsesSent += 1

        var bytes = packet.encoded()

        for fault in configuration.faults {
            if case let .corruptEveryNthResponse(n) = fault, n > 0, responsesSent % n == 0 {
                // Flip a payload bit so the checksum fails, which is what a
                // dropped BLE notification looks like from the client's side.
                if bytes.count > 4 { bytes[4] ^= 0xFF }
            }
        }

        // Fragment the way a BLE notification would.
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + configuration.chunkSize, bytes.count)
            outgoing.yield(Array(bytes[offset ..< end]))
            offset = end
        }
    }

    private func reply(_ command: ResponseCommand, _ data: [UInt8] = [0x01]) {
        send(NiimbotPacket(response: command, data: data))
    }

    // MARK: - Command handling

    private func handle(_ packet: NiimbotPacket) {
        guard let command = packet.requestCommand else {
            reply(.notSupported, [0x00])
            return
        }

        for fault in configuration.faults {
            switch fault {
            case let .silentTo(silent) where silent == command:
                return
            case let .unsupported(unsupported) where unsupported == command:
                reply(.notSupported, [0x00])
                return
            default:
                continue
            }
        }

        switch command {
        case .connect:
            let result: ConnectResult = switch configuration.protocolVersion {
            case 0: .connected
            case 1: .connectedNew
            default: .connectedV3
            }
            reply(.connect, [result.rawValue])

        case .printerStatusData:
            // Bytes 11 and 12 carry the version as a two-digit decimal.
            var data = [UInt8](repeating: 0, count: 13)
            data[10] = 0
            switch configuration.protocolVersion {
            case 3: (data[11], data[12]) = (2, 4)
            case 4: (data[11], data[12]) = (3, 0)
            case 5: (data[11], data[12]) = (3, 2)
            default: (data[11], data[12]) = (1, 0)
            }
            reply(.printerStatusData, data)

        case .printerInfo:
            handlePrinterInfo(packet)

        case .heartbeat:
            handleHeartbeat(packet)

        case .rfidInfo:
            handleRFID()

        case .setDensity:
            recording.density = Int(packet.data.first ?? 0)
            reply(.setDensity, [0x01])

        case .setLabelType:
            recording.labelType = LabelType(rawValue: packet.data.first ?? 0)
            reply(.setLabelType, [0x01])

        case .printStart:
            if packet.data.count >= 2 {
                recording.declaredTotalPages = Int(UInt16(bigEndianBytes: packet.data))
            }
            pagesCompleted = 0
            reply(.printStart, [0x01])

        case .printClear:
            recording.didCallPrintClear = true
            reply(.printClear, [0x01])

        case .pageStart:
            beginPage()
            reply(.pageStart, [0x01])

        case .setPageSize:
            handlePageSize(packet)
            reply(.setPageSize, [0x01])

        case .printQuantity:
            pageCopies = Int(UInt16(bigEndianBytes: packet.data))
            reply(.printQuantity, [0x01])

        case .printBitmapRow:
            handleBitmapRow(packet, indexed: false)

        case .printBitmapRowIndexed:
            handleBitmapRow(packet, indexed: true)

        case .printEmptyRow:
            handleEmptyRow(packet)

        case .printerCheckLine:
            recording.checkLines.append(Int(UInt16(bigEndianBytes: packet.data)))
            reply(.printerCheckLine, [0x01])

        case .pageEnd:
            finishPage()
            reply(.pageEnd, [0x01])

        case .printEnd:
            recording.didCallPrintEnd = true
            reply(.printEnd, [0x01])

        case .printStatus:
            handlePrintStatus()

        case .cancelPrint:
            reply(.cancelPrint, [0x01])

        case .printerReset:
            reply(.printerReset, [0x01])

        case .soundSettings:
            reply(.soundSettings, packet.data.count >= 3 ? packet.data : [0x01, 0x01, 0x01])

        case .setAutoShutdownTime:
            reply(.setAutoShutdownTime, [0x01])

        case .labelPositioningCalibration:
            reply(.labelPositioningCalibration, [0x01])

        case .printTestPage:
            reply(.printTestPage, [0x01])

        case .halfCut:
            reply(.halfCut, [0x01])

        case .tubeTypeAndWidth:
            reply(.tubeTypeAndWidth, [0x01])

        case .printerConfig2:
            reply(.printerConfig2, [0x01])

        default:
            if let responses = command.validResponses, let first = responses.first {
                reply(first, [0x01])
            }
        }
    }

    private func handlePrinterInfo(_ packet: NiimbotPacket) {
        guard let raw = packet.data.first,
              let type = PrinterInfoType(rawValue: raw),
              // Responses are the info command plus the requested field number.
              let response = ResponseCommand(rawValue: RequestCommand.printerInfo.rawValue + raw)
        else {
            reply(.notSupported, [0x00])
            return
        }

        switch type {
        case .printerModelID:
            let id = configuration.model.ids.first ?? 0
            send(NiimbotPacket(response: response, data: id.bigEndianBytes))
        case .serialNumber:
            send(NiimbotPacket(response: response, data: Array(configuration.serialNumber.utf8)))
        case .bluetoothAddress:
            send(NiimbotPacket(response: response, data: configuration.bluetoothAddress))
        case .batteryChargeLevel:
            send(NiimbotPacket(response: response, data: [configuration.batteryLevel.rawValue]))
        case .autoShutdownTime:
            send(NiimbotPacket(response: response, data: [AutoShutdownTime.slot3.rawValue]))
        case .labelType:
            send(NiimbotPacket(response: response, data: [configuration.labelType.rawValue]))
        case .softwareVersion:
            send(NiimbotPacket(
                response: response,
                data: [configuration.softwareVersion.0, configuration.softwareVersion.1]
            ))
        case .hardwareVersion:
            send(NiimbotPacket(
                response: response,
                data: [configuration.hardwareVersion.0, configuration.hardwareVersion.1]
            ))
        case .density:
            send(NiimbotPacket(
                response: response,
                data: [UInt8(clamping: recording.density ?? configuration.model.densityDefault)]
            ))
        default:
            send(NiimbotPacket(response: response, data: [0x01]))
        }
    }

    private func handleHeartbeat(_ packet: NiimbotPacket) {
        let type = HeartbeatType(rawValue: packet.data.first ?? 1) ?? .advanced1

        if type == .advanced2 {
            // [skip 2][charge][temp][lid][paper][paperRFID][ribbonRFID][ribbon]
            var data = [UInt8](repeating: 0, count: 9)
            data[2] = configuration.batteryLevel.rawValue
            data[3] = 73
            data[4] = configuration.lidClosed ? 0 : 1
            data[5] = configuration.paperInserted ? 0 : 1
            data[6] = configuration.rfid != nil ? 1 : 0
            data[7] = 0
            data[8] = 1
            reply(.heartbeatAdvanced2, data)
            return
        }

        // The 13-byte advanced1 layout, as the B1 family reports it.
        var data = [UInt8](repeating: 0, count: 13)
        data[9] = configuration.lidClosed ? 0 : 1
        data[10] = configuration.batteryLevel.rawValue
        data[11] = configuration.paperInserted ? 0 : 1
        data[12] = configuration.rfid != nil ? 1 : 0
        reply(.heartbeatAdvanced1, data)
    }

    private func handleRFID() {
        guard let rfid = configuration.rfid else {
            reply(.rfidInfo, [0x00])
            return
        }
        var data = [UInt8](hexString: rfid.uuid)
        data += [UInt8(rfid.barcode.utf8.count)] + Array(rfid.barcode.utf8)
        data += [UInt8(rfid.serialNumber.utf8.count)] + Array(rfid.serialNumber.utf8)
        data += UInt16(clamping: rfid.totalLabels).bigEndianBytes
        data += UInt16(clamping: rfid.usedLabels).bigEndianBytes
        data += [rfid.consumableType.rawValue]
        reply(.rfidInfo, data)
    }

    private func handlePageSize(_ packet: NiimbotPacket) {
        let data = packet.data
        switch data.count {
        case 2:
            pageRows = Int(UInt16(bigEndianBytes: data))
            pageColumns = configuration.model.printheadPixels
        case 4:
            pageRows = Int(UInt16(bigEndianBytes: Array(data[0 ..< 2])))
            pageColumns = Int(UInt16(bigEndianBytes: Array(data[2 ..< 4])))
        default:
            guard data.count >= 6 else { return }
            pageRows = Int(UInt16(bigEndianBytes: Array(data[0 ..< 2])))
            pageColumns = Int(UInt16(bigEndianBytes: Array(data[2 ..< 4])))
            pageCopies = Int(UInt16(bigEndianBytes: Array(data[4 ..< 6])))
        }
        allocatePage()
    }

    private func beginPage() {
        pageRows = 0
        pageColumns = 0
        pageCopies = 1
        pixels = []
        rowsReceived = 0
    }

    private func allocatePage() {
        guard pageRows > 0, pageColumns > 0 else { return }
        pixels = [Bool](repeating: false, count: pageRows * pageColumns)
    }

    private func finishPage() {
        defer {
            pagesCompleted += pageCopies
            pollsSincePageEnd = 0
        }
        guard pageRows > 0, pageColumns > 0,
              pixels.count == pageRows * pageColumns,
              let bitmap = MonochromeBitmap(width: pageColumns, height: pageRows, pixels: pixels)
        else { return }
        recording.pages.append(bitmap)
        recording.copiesPerPage.append(pageCopies)
    }

    private func handleBitmapRow(_ packet: NiimbotPacket, indexed: Bool) {
        let data = packet.data
        guard data.count >= 6 else { return }
        let position = Int(UInt16(bigEndianBytes: Array(data[0 ..< 2])))
        let repeatCount = Int(data[5])
        let payload = Array(data[6...])

        if indexed {
            recording.indexedRowCount += 1
        } else {
            recording.fullRowCount += 1
        }

        var row = [Bool](repeating: false, count: pageColumns)
        if indexed {
            var index = 0
            while index + 1 < payload.count {
                let bit = Int(UInt16(bigEndianBytes: Array(payload[index ..< (index + 2)])))
                if bit < pageColumns { row[bit] = true }
                index += 2
            }
        } else {
            for (byteIndex, byte) in payload.enumerated() {
                for bit in 0 ..< 8 where byte & (0x80 >> UInt8(bit)) != 0 {
                    let column = byteIndex * 8 + bit
                    if column < pageColumns { row[column] = true }
                }
            }
        }

        write(row: row, at: position, repeatCount: repeatCount)
    }

    private func handleEmptyRow(_ packet: NiimbotPacket) {
        guard packet.data.count >= 3 else { return }
        let position = Int(UInt16(bigEndianBytes: Array(packet.data[0 ..< 2])))
        let repeatCount = Int(packet.data[2])
        recording.blankRowCount += 1
        write(row: [Bool](repeating: false, count: pageColumns), at: position, repeatCount: repeatCount)
    }

    private func write(row: [Bool], at position: Int, repeatCount: Int) {
        guard pageColumns > 0, pageRows > 0, pixels.count == pageRows * pageColumns else { return }
        for offset in 0 ..< max(1, repeatCount) {
            let y = position + offset
            guard y >= 0, y < pageRows else { continue }
            let start = y * pageColumns
            for x in 0 ..< pageColumns { pixels[start + x] = row[x] }
            rowsReceived += 1
        }

        for fault in configuration.faults {
            if case let .reportError(code, afterRows) = fault, rowsReceived >= afterRows,
               reportedError == nil
            {
                reportedError = code
                reply(.printError, [code.rawValue])
            }
        }
    }

    private func handlePrintStatus() {
        if let reportedError {
            reply(.printError, [reportedError.rawValue])
            return
        }

        // Progress ramps across the configured number of polls so that a client
        // which assumes instant completion is caught here rather than on paper.
        pollsSincePageEnd += 1
        let ratio = min(1.0, Double(pollsSincePageEnd) / Double(configuration.pollsPerPage))
        let progress = UInt8(ratio * 100)
        let page = ratio >= 1 ? pagesCompleted : max(0, pagesCompleted - 1)

        reply(
            .printStatus,
            UInt16(clamping: page).bigEndianBytes + [progress, progress]
        )
    }
}

/// A ``PrinterTransport`` wired to an in-process ``SimulatedPrinter``.
public struct SimulatedPrinterTransport: PrinterTransport {
    public let printer: SimulatedPrinter
    public let displayName: String
    public let identifier: String

    public init(
        printer: SimulatedPrinter = SimulatedPrinter(),
        displayName: String = "Simulated printer",
        identifier: String = "simulated"
    ) {
        self.printer = printer
        self.displayName = displayName
        self.identifier = identifier
    }

    public init(configuration: SimulatedPrinter.Configuration) {
        self.init(printer: SimulatedPrinter(configuration: configuration))
    }

    public var maximumWriteSize: Int {
        get async { 512 }
    }

    public var isConnected: Bool {
        get async { await printer.isConnected }
    }

    public func connect() async throws {
        _ = await printer.isConnected
    }

    public func disconnect() async {
        await printer.close()
    }

    public func send(_ bytes: [UInt8]) async throws {
        await printer.receive(bytes)
    }

    public func incomingBytes() async -> AsyncStream<[UInt8]> {
        await printer.open()
    }
}
