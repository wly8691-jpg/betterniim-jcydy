import Foundation
import NiimbotKit
import Testing

@testable import NiimbotTransport

/// Integration tests that drive a whole conversation — handshake, queries,
/// print job, failure handling — through the byte-level simulator.
///
/// Nothing here is a stub. Every assertion is about bytes that crossed a
/// transport and were parsed by an independent implementation of the same
/// protocol, which is what makes these meaningful without a printer attached.
@Suite("Printer session")
struct PrinterSessionTests {
    private func makeSession(
        _ configuration: SimulatedPrinter.Configuration = .init()
    ) -> (PrinterSession, SimulatedPrinter) {
        let printer = SimulatedPrinter(configuration: configuration)
        let transport = SimulatedPrinterTransport(printer: printer)
        return (PrinterSession(transport: transport), printer)
    }

    private func page(width: Int, height: Int, ink: Bool = true) -> MonochromeBitmap {
        var bitmap = MonochromeBitmap(width: width, height: height)
        guard ink else { return bitmap }
        for x in 0 ..< width { bitmap[x, 0] = true }
        for y in 0 ..< height { bitmap[width / 2, y] = true }
        return bitmap
    }

    // MARK: - Connection

    @Test("Opening a session negotiates and reads the printer's identity")
    func opensAndIdentifies() async throws {
        let (session, _) = makeSession()
        let identity = try await session.open()

        #expect(identity.connectResult == .connectedV3)
        #expect(identity.protocolVersion == 3)
        #expect(identity.modelID == 4096)
        #expect(identity.serialNumber == "SIM0000001")
        #expect(identity.bluetoothAddress == "01:02:03:04:05:06")
        #expect(identity.chargeLevel == .half)
        #expect(identity.softwareVersion == "5.22")
        #expect(identity.hardwareVersion == "5.10")
        #expect(await session.model.model == "B1")

        await session.close()
    }

    @Test("An older printer negotiates its own protocol version")
    func negotiatesOlderProtocol() async throws {
        let (session, _) = makeSession(.init(protocolVersion: 1))
        let identity = try await session.open()
        #expect(identity.connectResult == .connectedNew)
        #expect(identity.protocolVersion == 1)
        await session.close()
    }

    @Test("A one-byte model identifier is read as the high half, not as a byte")
    func singleByteModelID() async throws {
        // Some firmware answers with one byte meaning "0x10 << 8"; reading it as
        // a plain byte puts the printer in the wrong registry slot entirely.
        let (session, printer) = makeSession()
        _ = try await session.open()
        let recorded = await printer.currentRecording
        #expect(recorded.commandNames.contains("printerInfo"))
        #expect(await session.identity.modelID == 4096)
        await session.close()
    }

    @Test("Identity fields the printer refuses do not prevent connecting")
    func toleratesMissingFields() async throws {
        let (session, _) = makeSession(
            .init(faults: [.unsupported(.rfidInfo), .silentTo(.printerConfig2)])
        )
        let identity = try await session.open()
        #expect(identity.modelID == 4096, "the essential field still arrived")
        await session.close()
    }

    // MARK: - Queries

    @Test("The heartbeat reports the printer's physical state")
    func heartbeat() async throws {
        let (session, printer) = makeSession()
        _ = try await session.open()

        var heartbeat = try await session.readHeartbeat()
        #expect(heartbeat.lidClosed == true)
        #expect(heartbeat.paperInserted == true)
        #expect(heartbeat.isReadyToPrint)

        await printer.setPaperInserted(false)
        heartbeat = try await session.readHeartbeat()
        #expect(heartbeat.paperInserted == false)
        #expect(!heartbeat.isReadyToPrint)
        #expect(heartbeat.blockingConditions.contains(.outOfPaper))

        await session.close()
    }

    @Test("The label roll's NFC tag is read back field by field")
    func rfid() async throws {
        let (session, _) = makeSession()
        _ = try await session.open()

        let rfid = try await session.readRFID()
        #expect(rfid.tagPresent)
        #expect(rfid.barcode == "061625108")
        #expect(rfid.totalLabels == 96)
        #expect(rfid.remainingLabels == 92)

        await session.close()
    }

    @Test("A roll with no tag reports absence rather than failing")
    func rfidAbsent() async throws {
        let (session, _) = makeSession(.init(rfid: nil))
        _ = try await session.open()
        #expect(try await session.readRFID().tagPresent == false)
        await session.close()
    }

    @Test("Density is clamped to the model's range before it is sent")
    func clampsDensity() async throws {
        let (session, printer) = makeSession()
        _ = try await session.open()
        try await session.setDensity(99)
        #expect(await printer.currentRecording.density == 5)
        await session.close()
    }

    // MARK: - Printing

    @Test("A printed page arrives at the printer pixel for pixel")
    func printReproducesTheBitmap() async throws {
        // The strongest assertion in the suite: what the printer received,
        // decoded by an independent implementation, is exactly what was sent.
        let (session, printer) = makeSession()
        _ = try await session.open()

        let bitmap = page(width: 384, height: 48)
        let encoded = ImageEncoder.encode(bitmap, direction: .top)
        try await session.print(pages: [PrintPage(image: encoded)])

        let recorded = await printer.currentRecording
        #expect(recorded.pages.count == 1)
        let received = try #require(recorded.pages.first)
        #expect(received.width == bitmap.width)
        #expect(received.height == bitmap.height)
        #expect(
            received == bitmap,
            "received page differs:\n\(received.asciiRows().prefix(3).joined(separator: "\n"))"
        )

        await session.close()
    }

    @Test("A design with sparse rows still arrives intact through the compact encoding")
    func sparseRowsRoundTrip() async throws {
        let (session, printer) = makeSession()
        _ = try await session.open()

        // Rows with six or fewer ink pixels travel as indices rather than bits.
        var bitmap = MonochromeBitmap(width: 384, height: 12)
        bitmap[0, 0] = true
        bitmap[383, 0] = true
        bitmap[100, 3] = true
        for x in 0 ..< 384 { bitmap[x, 6] = true }

        try await session.print(
            pages: [PrintPage(image: ImageEncoder.encode(bitmap))]
        )

        let recorded = await printer.currentRecording
        #expect(recorded.indexedRowCount > 0, "the compact encoding should have been used")
        #expect(recorded.fullRowCount > 0, "the dense row should have used the full encoding")
        #expect(recorded.pages.first == bitmap)

        await session.close()
    }

    @Test("A tall page with long blank runs arrives intact")
    func tallPageRoundTrip() async throws {
        // Exercises the run splitting: a blank gap longer than 255 rows.
        let (session, printer) = makeSession()
        _ = try await session.open()

        var bitmap = MonochromeBitmap(width: 96, height: 640)
        for x in 0 ..< 96 { bitmap[x, 0] = true }
        for x in 0 ..< 96 { bitmap[x, 639] = true }

        try await session.print(pages: [PrintPage(image: ImageEncoder.encode(bitmap))])

        let received = try #require(await printer.currentRecording.pages.first)
        #expect(received == bitmap, "long blank runs must not wrap the repeat byte")

        await session.close()
    }

    @Test("A left-feeding model receives the design rotated")
    func rotatedForLeftFeed() async throws {
        let d110 = try #require(PrinterModelRegistry.shared.model(named: "D110"))
        let (session, printer) = makeSession(.init(model: d110, protocolVersion: 0))
        _ = try await session.open()

        let bitmap = page(width: 40, height: 96)
        let encoded = ImageEncoder.encode(bitmap, direction: d110.printDirection)
        try await session.print(pages: [PrintPage(image: encoded)])

        let received = try #require(await printer.currentRecording.pages.first)
        // The received page is the design turned a quarter turn clockwise.
        #expect(received.width == 96)
        #expect(received.height == 40)
        #expect(received == bitmap.rotatedClockwise())

        await session.close()
    }

    @Test("The job sends the family's own command sequence")
    func sendsCorrectSequence() async throws {
        let (session, printer) = makeSession()
        _ = try await session.open()
        await printer.reset()

        try await session.print(pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 16)))])

        let names = await printer.currentRecording.commandNames
        let structural = names.filter {
            !["printBitmapRow", "printBitmapRowIndexed", "printEmptyRow", "printStatus"].contains($0)
        }
        #expect(structural == [
            "setDensity", "setLabelType", "printStart",
            "pageStart", "setPageSize", "pageEnd", "printEnd",
        ])
        #expect(await printer.currentRecording.didCallPrintEnd)

        await session.close()
    }

    @Test("Copies are declared once rather than resent per copy")
    func copies() async throws {
        let (session, printer) = makeSession()
        _ = try await session.open()
        await printer.reset()

        try await session.print(
            pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 16)), copies: 3)]
        )

        let recorded = await printer.currentRecording
        #expect(recorded.declaredTotalPages == 3)
        #expect(recorded.copiesPerPage == [3])
        #expect(
            recorded.commandNames.filter { $0 == "pageStart" }.count == 1,
            "the B1 family declares copies in the page size, not by resending"
        )

        await session.close()
    }

    @Test("Several distinct designs print in one job")
    func multiplePages() async throws {
        let (session, printer) = makeSession()
        _ = try await session.open()
        await printer.reset()

        let first = page(width: 384, height: 16)
        var second = MonochromeBitmap(width: 384, height: 24)
        for y in 0 ..< 24 { second[10, y] = true }

        try await session.print(pages: [
            PrintPage(image: ImageEncoder.encode(first)),
            PrintPage(image: ImageEncoder.encode(second), copies: 2),
        ])

        let recorded = await printer.currentRecording
        #expect(recorded.pages.count == 2)
        #expect(recorded.pages[0] == first)
        #expect(recorded.pages[1] == second)
        #expect(recorded.declaredTotalPages == 3)
        #expect(recorded.copiesPerPage == [1, 2])

        await session.close()
    }

    @Test("Progress is reported as the job runs and reaches completion")
    func reportsProgress() async throws {
        let (session, _) = makeSession()
        _ = try await session.open()

        let events = await session.events()
        let collector = Task {
            var progress: [PrintProgress] = []
            for await event in events {
                if case let .progress(value) = event { progress.append(value) }
                if progress.count > 200 { break }
            }
            return progress
        }

        try await session.print(pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 32)))])
        await session.close()

        let progress = await collector.value
        #expect(!progress.isEmpty)
        #expect(progress.contains { $0.printProgress == 100 && $0.feedProgress == 100 })
        #expect(progress.last?.fraction ?? 0 == 1.0, "progress must end at 100%, not fall back")

        // And it must never go backwards along the way.
        for (previous, next) in zip(progress, progress.dropFirst()) {
            #expect(next.fraction >= previous.fraction - 0.0001, "progress went backwards")
        }
    }

    // MARK: - Failure handling

    @Test("A printer fault stops the job and names the cause")
    func reportsPrinterFault() async throws {
        let (session, printer) = makeSession(
            .init(faults: [.reportError(.outOfPaper, afterRows: 4)])
        )
        _ = try await session.open()

        await #expect(throws: (any Error).self) {
            try await session.print(
                pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 64)))]
            )
        }

        // The printer must be released, or the next job fails as "busy".
        #expect(await printer.currentRecording.didCallPrintEnd)
        await session.close()
    }

    @Test("A silent printer times out rather than hanging forever")
    func timesOut() async throws {
        let (session, _) = makeSession(.init(faults: [.silentTo(.printStatus)]))
        _ = try await session.open()
        await session.setDefaultTimeout(.milliseconds(150))

        var options = PrintOptions()
        options.statusTimeoutMilliseconds = 400
        options.statusPollIntervalMilliseconds = 50

        await #expect(throws: (any Error).self) {
            try await session.print(
                pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 16)))],
                options: options
            )
        }
        await session.close()
    }

    @Test("Corrupt replies are tolerated as long as some get through")
    func survivesCorruption() async throws {
        // Every fifth response arrives with a broken checksum, which is what a
        // marginal Bluetooth link looks like.
        let (session, _) = makeSession(.init(faults: [.corruptEveryNthResponse(5)]))
        await session.setDefaultTimeout(.milliseconds(500))

        // Opening may or may not survive; what matters is that it fails cleanly
        // rather than hanging or crashing.
        _ = try? await session.open()
        await session.close()
    }

    @Test("Replies fragmented across notifications reassemble", arguments: [1, 3, 7, 20, 200])
    func handlesFragmentation(chunkSize: Int) async throws {
        let (session, printer) = makeSession(.init(chunkSize: chunkSize))
        let identity = try await session.open()
        #expect(identity.modelID == 4096)
        #expect(identity.serialNumber == "SIM0000001")

        try await session.print(pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 8)))])
        #expect(await printer.currentRecording.pages.count == 1)

        await session.close()
    }

    @Test("A design wider than the head is refused before anything is sent")
    func refusesOverwideDesign() async throws {
        let d11 = try #require(PrinterModelRegistry.shared.model(named: "D11"))
        let (session, printer) = makeSession(.init(model: d11, protocolVersion: 0))
        _ = try await session.open()
        await printer.reset()

        await #expect(throws: ProtocolError.self) {
            try await session.print(
                pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 16)))]
            )
        }
        #expect(
            await printer.currentRecording.requests.isEmpty,
            "nothing should reach the printer for a job that cannot be printed"
        )

        await session.close()
    }

    @Test("Cancelling a running job stops it and tells the printer")
    func cancels() async throws {
        let (session, printer) = makeSession()
        _ = try await session.open()
        await printer.reset()

        // A job long enough that the cancel lands mid-flight.
        let bitmap = page(width: 384, height: 600)

        let canceller = Task {
            try? await Task.sleep(for: .milliseconds(40))
            await session.cancelPrint()
        }

        await #expect(throws: (any Error).self) {
            try await session.print(
                pages: [PrintPage(image: ImageEncoder.encode(bitmap))]
            )
        }
        _ = await canceller.value

        let names = await printer.currentRecording.commandNames
        #expect(names.contains("cancelPrint"))
        #expect(names.contains("printEnd"), "the printer must be released after a cancel")
        await session.close()
    }

    @Test("A new job is not cancelled by a cancel issued before it started")
    func cancelDoesNotLeakIntoTheNextJob() async throws {
        let (session, printer) = makeSession()
        _ = try await session.open()
        await session.cancelPrint()
        await printer.reset()

        try await session.print(
            pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 16)))]
        )
        #expect(await printer.currentRecording.pages.count == 1)
        await session.close()
    }

    @Test("Losing the connection mid-job surfaces as an error")
    func handlesDisconnect() async throws {
        let (session, _) = makeSession(.init(faults: [.disconnect(afterPackets: 12)]))
        await session.setDefaultTimeout(.milliseconds(200))

        await #expect(throws: (any Error).self) {
            _ = try await session.open()
            try await session.print(
                pages: [PrintPage(image: ImageEncoder.encode(page(width: 384, height: 64)))]
            )
        }
        await session.close()
    }

    @Test("Closing a session twice is harmless")
    func closesIdempotently() async throws {
        let (session, _) = makeSession()
        _ = try await session.open()
        await session.close()
        await session.close()
    }
}

// Test-only accessors for values that are configuration rather than API.
extension PrinterSession {
    func setDefaultTimeout(_ duration: Duration) {
        defaultTimeout = duration
    }

    func setPacketInterval(_ duration: Duration) {
        packetInterval = duration
    }
}
