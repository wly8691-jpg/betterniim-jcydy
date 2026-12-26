import Foundation
import NiimbotKit

/// How far along a print run is.
public struct PrintProgress: Hashable, Sendable {
    public let page: Int
    public let totalPages: Int
    /// Imaging progress for the current page, 0–100.
    public let printProgress: Int
    /// Feed progress for the current page, 0–100.
    public let feedProgress: Int
    /// Packets written so far, against the total the plan will write.
    public let packetsSent: Int
    public let totalPackets: Int

    public init(
        page: Int,
        totalPages: Int,
        printProgress: Int = 0,
        feedProgress: Int = 0,
        packetsSent: Int = 0,
        totalPackets: Int = 0
    ) {
        self.page = page
        self.totalPages = totalPages
        self.printProgress = printProgress
        self.feedProgress = feedProgress
        self.packetsSent = packetsSent
        self.totalPackets = totalPackets
    }

    /// Overall completion in `0...1`, blending transfer and imaging.
    ///
    /// Transfer dominates early and imaging late, because on a long job the
    /// bytes go out well before the paper moves and a bar that sat at 100% while
    /// the printer was still working would read as a hang.
    public var fraction: Double {
        guard totalPages > 0 else { return 0 }
        let transferred = totalPackets > 0 ? Double(packetsSent) / Double(totalPackets) : 1
        let pageFraction = (Double(printProgress) + Double(feedProgress)) / 200
        let completed = Double(max(0, page - 1)) + pageFraction
        let printed = completed / Double(totalPages)
        return min(1, max(printed, transferred * 0.5))
    }
}

/// Events a session emits while it is connected.
public enum PrinterEvent: Hashable, Sendable {
    case connected(PrinterIdentity)
    case disconnected
    case heartbeat(HeartbeatData)
    case progress(PrintProgress)
    case packetSent(NiimbotPacket)
    case packetReceived(NiimbotPacket)
    /// A row of the link-quality counters, for the diagnostics view.
    case linkQuality(droppedBytes: Int, corruptPackets: Int)
}

/// A live conversation with one printer.
///
/// The session owns framing, request/response correlation, timeouts, the
/// heartbeat, and the execution of a ``PrintPlan``. It knows nothing about
/// Bluetooth: give it a ``SimulatedPrinterTransport`` and the whole thing runs
/// in a unit test at full speed.
public actor PrinterSession {
    private let transport: any PrinterTransport
    private var parser = PacketStreamParser()

    private struct Waiter {
        let id: UUID
        let responses: [ResponseCommand]
        let catchesErrors: Bool
        let continuation: CheckedContinuation<NiimbotPacket, any Error>
    }

    private var waiters: [Waiter] = []
    private var readTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var eventContinuations: [UUID: AsyncStream<PrinterEvent>.Continuation] = [:]
    private var lastSendTime: ContinuousClock.Instant?
    private var isCancelled = false
    /// The most recent page progress a status poll reported.
    ///
    /// Carried into the packet-progress events so the reported fraction never
    /// falls back: without it, the `printEnd` sent after a completed page emits
    /// a fresh 0% and the progress bar visibly jumps backwards at the very end
    /// of every job.
    private var lastPageProgress = (page: 1, print: 0, feed: 0)

    /// What the printer told us about itself.
    public private(set) var identity = PrinterIdentity()

    /// The registry entry in force, or the generic profile.
    public private(set) var model: PrinterModelInfo = .generic(id: 0)

    /// Minimum gap between writes.
    ///
    /// Several models drop packets that arrive back to back over BLE. Ten
    /// milliseconds is the smallest gap that has proven reliable; the cost on a
    /// typical page is well under a second.
    public var packetInterval: Duration = .milliseconds(10)

    /// How long a request waits for its response before giving up.
    public var defaultTimeout: Duration = .seconds(2)

    public let registry: PrinterModelRegistry

    public init(transport: any PrinterTransport, registry: PrinterModelRegistry = .shared) {
        self.transport = transport
        self.registry = registry
    }

    public var transportName: String { transport.displayName }
    public var transportIdentifier: String { transport.identifier }

    // MARK: - Events

    /// Session events as they happen.
    public func events() -> AsyncStream<PrinterEvent> {
        let (stream, continuation) = AsyncStream<PrinterEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(512)
        )
        let token = UUID()
        eventContinuations[token] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeEventContinuation(token) }
        }
        return stream
    }

    private func removeEventContinuation(_ token: UUID) {
        eventContinuations.removeValue(forKey: token)
    }

    private func emit(_ event: PrinterEvent) {
        for continuation in eventContinuations.values { continuation.yield(event) }
    }

    // MARK: - Lifecycle

    /// Connect the transport, negotiate, and read the printer's identity.
    @discardableResult
    public func open() async throws -> PrinterIdentity {
        try await transport.connect()
        startReading(await transport.incomingBytes())

        try await negotiate()
        await loadIdentity()

        emit(.connected(identity))
        return identity
    }

    public func close() async {
        stopHeartbeat()
        readTask?.cancel()
        readTask = nil
        failAllWaiters(with: TransportError.notConnected)
        await transport.disconnect()
        parser.reset()
        emit(.disconnected)
        for continuation in eventContinuations.values { continuation.finish() }
        eventContinuations.removeAll()
    }

    private func startReading(_ stream: AsyncStream<[UInt8]>) {
        readTask = Task { [weak self] in
            for await chunk in stream {
                await self?.ingest(chunk)
            }
            await self?.handleStreamEnded()
        }
    }

    private func handleStreamEnded() {
        failAllWaiters(with: TransportError.disconnectedUnexpectedly)
        emit(.disconnected)
    }

    private func ingest(_ chunk: [UInt8]) {
        let packets = parser.append(chunk)
        guard !packets.isEmpty else { return }
        for packet in packets {
            guard let standard = packet.standard else { continue }
            emit(.packetReceived(standard))
            deliver(standard)
        }
        emit(
            .linkQuality(
                droppedBytes: parser.droppedByteCount,
                corruptPackets: parser.corruptPacketCount
            )
        )
    }

    /// Hand a received packet to the waiter that asked for it.
    ///
    /// Error packets are matched against the oldest waiter that opted into
    /// catching them, because the firmware answers a bad request with a bare
    /// error whose command byte says nothing about what it was answering.
    private func deliver(_ packet: NiimbotPacket) {
        guard let response = packet.responseCommand else { return }

        if response.isError {
            guard let index = waiters.firstIndex(where: { $0.catchesErrors }) else { return }
            let waiter = waiters.remove(at: index)
            let error: any Error = if response == .notSupported {
                ProtocolError.malformedResponse(command: .notSupported, reason: "unsupported command")
            } else {
                ProtocolError.printerReported(
                    PrinterErrorCode(rawValue: packet.data.first ?? 0) ?? .dataError
                )
            }
            waiter.continuation.resume(throwing: error)
            return
        }

        guard let index = waiters.firstIndex(where: {
            $0.responses.isEmpty || $0.responses.contains(response)
        }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(returning: packet)
    }

    private func failAllWaiters(with error: any Error) {
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.continuation.resume(throwing: error) }
    }

    // MARK: - Sending

    /// Write a packet without waiting for anything.
    public func sendOneWay(_ packet: NiimbotPacket) async throws {
        try await pace()
        try await transport.send(packet.encoded())
        emit(.packetSent(packet))
    }

    /// Write a packet and wait for one of its valid responses.
    @discardableResult
    public func send(
        _ packet: NiimbotPacket,
        timeout: Duration? = nil,
        catchErrors: Bool = true
    ) async throws -> NiimbotPacket {
        if packet.isOneWay {
            try await sendOneWay(packet)
            return NiimbotPacket(command: 0x00, data: [])
        }

        let deadline = timeout ?? defaultTimeout
        let token = UUID()

        try await pace()

        return try await withThrowingTaskGroup(of: NiimbotPacket.self) { group in
            group.addTask { [self] in
                try await withCheckedThrowingContinuation { continuation in
                    Task {
                        await self.appendWaiter(
                            Waiter(
                                id: token,
                                responses: packet.validResponses,
                                catchesErrors: catchErrors,
                                continuation: continuation
                            )
                        )
                        do {
                            try await self.writeAndAnnounce(packet)
                        } catch {
                            await self.resumeWaiter(token, throwing: error)
                        }
                    }
                }
            }
            group.addTask { [self] in
                try await Task.sleep(for: deadline)
                await self.resumeWaiter(
                    token,
                    throwing: ProtocolError.timeout(
                        command: packet.requestCommand ?? .heartbeat,
                        afterSeconds: Double(deadline.components.seconds)
                            + Double(deadline.components.attoseconds) / 1e18
                    )
                )
                throw CancellationError()
            }

            do {
                guard let result = try await group.next() else {
                    throw TransportError.disconnectedUnexpectedly
                }
                group.cancelAll()
                return result
            } catch {
                group.cancelAll()
                await removeWaiter(token)
                throw error
            }
        }
    }

    private func appendWaiter(_ waiter: Waiter) {
        waiters.append(waiter)
    }

    private func removeWaiter(_ token: UUID) {
        waiters.removeAll { $0.id == token }
    }

    private func resumeWaiter(_ token: UUID, throwing error: any Error) {
        guard let index = waiters.firstIndex(where: { $0.id == token }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(throwing: error)
    }

    private func writeAndAnnounce(_ packet: NiimbotPacket) async throws {
        try await transport.send(packet.encoded())
        emit(.packetSent(packet))
    }

    /// Hold off long enough that the previous write has settled.
    private func pace() async throws {
        guard packetInterval > .zero else { return }
        if let last = lastSendTime {
            let elapsed = ContinuousClock.now - last
            if elapsed < packetInterval {
                try await Task.sleep(for: packetInterval - elapsed)
            }
        }
        lastSendTime = ContinuousClock.now
    }

    // MARK: - Negotiation

    private func negotiate() async throws {
        let response = try await send(PacketBuilder.connect(), timeout: .seconds(3))
        let result = ConnectResult(rawValue: response.data.first ?? 0) ?? .connected
        identity.connectResult = result

        if let implied = result.impliedProtocolVersion {
            identity.protocolVersion = implied
        } else {
            let status = PrinterStatusData.parse(
                try await send(PacketBuilder.printerStatusData()).data
            )
            identity.protocolVersion = status.protocolVersion
            identity.supportsColor = status.supportsColor
        }
    }

    /// Read every identity field, tolerating the ones this model does not answer.
    ///
    /// Only the model identifier is required: without it there is no way to pick
    /// a print family. Everything else is decoration, and a printer that refuses
    /// to report its serial number should still print.
    private func loadIdentity() async {
        if let modelID = try? await readModelID() {
            identity.modelID = modelID
            model = registry.model(forID: modelID)
        }
        identity.serialNumber = try? await readSerialNumber()
        identity.bluetoothAddress = try? await readBluetoothAddress()
        identity.chargeLevel = try? await readChargeLevel()
        identity.autoShutdownTime = try? await readAutoShutdownTime()
        identity.labelType = try? await readLabelType()
        identity.hardwareVersion = try? await readVersion(.hardwareVersion)
        identity.softwareVersion = try? await readVersion(.softwareVersion)
    }

    private func readModelID() async throws -> UInt16 {
        let data = try await send(PacketBuilder.printerInfo(.printerModelID)).data
        guard !data.isEmpty else {
            throw ProtocolError.malformedResponse(
                command: .printerInfoPrinterCode, reason: "empty model id"
            )
        }
        // A one-byte answer is the high half of the identifier; the low half is
        // implicitly zero. Reading it as a plain byte puts every such printer in
        // the wrong registry slot.
        if data.count == 1 { return UInt16(data[0]) << 8 }
        return UInt16(bigEndianBytes: data)
    }

    private func readSerialNumber() async throws -> String {
        let data = try await send(PacketBuilder.printerInfo(.serialNumber)).data
        guard data.count >= 4 else { return "" }
        if data.count >= 8 { return String(decoding: data, as: UTF8.self) }
        return data.prefix(4).hexString(separator: "").uppercased()
    }

    /// The address the printer reports for itself.
    ///
    /// Reported in the byte order the firmware sends, deliberately. The
    /// reference implementations reverse these bytes; on the B1 this project
    /// verified against, the firmware sends `27 09 13 39 43 f7` while macOS
    /// reports the classic Bluetooth address as `13:27:09:39:43:F7`, and the
    /// reversal matches neither. Treat the value as informational — see
    /// docs/PROTOCOL.md.
    private func readBluetoothAddress() async throws -> String {
        let data = try await send(PacketBuilder.printerInfo(.bluetoothAddress)).data
        guard !data.isEmpty else { return "" }
        return data.hexString(separator: ":").uppercased()
    }

    private func readChargeLevel() async throws -> BatteryChargeLevel {
        let data = try await send(PacketBuilder.printerInfo(.batteryChargeLevel)).data
        guard let raw = data.first, let level = BatteryChargeLevel(rawValue: raw) else {
            throw ProtocolError.malformedResponse(
                command: .printerInfoChargeLevel, reason: "bad charge level"
            )
        }
        return level
    }

    private func readAutoShutdownTime() async throws -> AutoShutdownTime {
        let data = try await send(PacketBuilder.printerInfo(.autoShutdownTime)).data
        guard let raw = data.first, let value = AutoShutdownTime(rawValue: raw) else {
            throw ProtocolError.malformedResponse(
                command: .printerInfoAutoShutdownTime, reason: "bad shutdown time"
            )
        }
        return value
    }

    private func readLabelType() async throws -> LabelType {
        let data = try await send(PacketBuilder.printerInfo(.labelType)).data
        guard let raw = data.first, let value = LabelType(rawValue: raw) else {
            throw ProtocolError.malformedResponse(
                command: .printerInfoLabelType, reason: "bad label type"
            )
        }
        return value
    }

    /// Read a version field.
    ///
    /// The encoding is not consistent across models — some report `major` and
    /// `minor` in two bytes, some a hundredths-scaled integer — so the raw bytes
    /// are formatted as `x.yy` and the hex is kept for the diagnostics view.
    private func readVersion(_ type: PrinterInfoType) async throws -> String {
        let data = try await send(PacketBuilder.printerInfo(type)).data
        guard data.count >= 2 else { return data.hexString(separator: "") }
        return String(format: "%d.%02d", Int(data[0]), Int(data[1]))
    }

    // MARK: - Queries

    public func readRFID() async throws -> RFIDInfo {
        try RFIDInfo.parse(try await send(PacketBuilder.rfidInfo()).data)
    }

    public func readRibbonRFID() async throws -> RFIDInfo {
        try RFIDInfo.parse(try await send(PacketBuilder.ribbonRFIDInfo()).data)
    }

    public func readHeartbeat() async throws -> HeartbeatData {
        let version = identity.protocolVersion ?? 0
        let type: HeartbeatType = version >= 3 ? .advanced2 : .advanced1
        let response = try await send(PacketBuilder.heartbeat(type), timeout: .milliseconds(800))

        switch response.responseCommand {
        case .heartbeatAdvanced1:
            return try HeartbeatData.parseAdvanced1(response.data, modelID: identity.modelID)
        case .heartbeatAdvanced2:
            return try HeartbeatData.parseAdvanced2(response.data)
        default:
            // Basic heartbeats carry no fields worth reading, but a reply at all
            // proves the link is alive, which is the point of the poll.
            return HeartbeatData()
        }
    }

    public func readPrintStatus() async throws -> PrintStatus {
        try PrintStatus.parse(try await send(PacketBuilder.printStatus()).data)
    }

    public func setDensity(_ value: Int) async throws {
        _ = try await send(PacketBuilder.setDensity(model.clampDensity(value)))
    }

    public func setLabelType(_ type: LabelType) async throws {
        _ = try await send(PacketBuilder.setLabelType(type))
    }

    public func setAutoShutdownTime(_ time: AutoShutdownTime) async throws {
        _ = try await send(PacketBuilder.setAutoShutdownTime(time))
    }

    public func setSoundEnabled(_ item: SoundSettingItem, _ enabled: Bool) async throws {
        _ = try await send(PacketBuilder.setSoundEnabled(item, enabled))
    }

    /// Feed and re-measure the gap between labels.
    ///
    /// Ejects a substantial length of stock on most models, so callers should
    /// confirm with the user first.
    public func calibrateLabelPosition(_ value: Int = 1) async throws {
        _ = try await send(PacketBuilder.labelPositioningCalibration(value), timeout: .seconds(20))
    }

    public func printTestPage() async throws {
        _ = try await send(PacketBuilder.printTestPage(), timeout: .seconds(10))
    }

    // MARK: - Heartbeat

    /// Poll the printer so lid, paper and battery stay current in the UI.
    public func startHeartbeat(interval: Duration = .seconds(2)) {
        stopHeartbeat()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard let self else { return }
                if let data = try? await readHeartbeat() {
                    await self.emitHeartbeat(data)
                }
            }
        }
    }

    private func emitHeartbeat(_ data: HeartbeatData) {
        emit(.heartbeat(data))
    }

    public func stopHeartbeat() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
    }

    // MARK: - Printing

    /// Ask the running job to stop at the next safe point.
    public func cancelPrint() {
        isCancelled = true
    }

    /// Execute a plan.
    ///
    /// The heartbeat is suspended for the duration: a status query interleaved
    /// with bitmap rows is answered out of order by several models and corrupts
    /// the page.
    public func execute(_ plan: PrintPlan) async throws {
        isCancelled = false
        lastPageProgress = (page: 1, print: 0, feed: 0)
        let hadHeartbeat = heartbeatTask != nil
        stopHeartbeat()
        defer { if hadHeartbeat { startHeartbeat() } }

        let totalPackets = plan.packets.count
        var packetsSent = 0

        do {
            for step in plan.steps {
                if isCancelled {
                    _ = try? await send(PacketBuilder.cancelPrint(), timeout: .seconds(2))
                    throw CancellationError()
                }

                switch step {
                case let .send(packet):
                    _ = try await send(packet, timeout: .milliseconds(2000))
                    packetsSent += 1

                case let .sendIgnoringResponse(packet):
                    try await sendOneWay(packet)
                    packetsSent += 1

                case let .sendUntilAcknowledged(packet, attempts, delay):
                    try await sendUntilAcknowledged(
                        packet, attempts: attempts, delayMilliseconds: delay
                    )
                    packetsSent += 1

                case let .awaitCompletion(strategy):
                    try await awaitCompletion(strategy, totalPages: plan.declaredPageCount)
                }

                if case .awaitCompletion = step {} else {
                    emit(
                        .progress(
                            PrintProgress(
                                page: lastPageProgress.page,
                                totalPages: plan.declaredPageCount,
                                printProgress: lastPageProgress.print,
                                feedProgress: lastPageProgress.feed,
                                packetsSent: packetsSent,
                                totalPackets: totalPackets
                            )
                        )
                    )
                }
            }
        } catch {
            // Always try to release the printer. Leaving a job open makes the
            // next print fail with `printerBusy` until the device is restarted.
            _ = try? await send(PacketBuilder.printEnd(), timeout: .seconds(2))
            throw error
        }
    }

    private func sendUntilAcknowledged(
        _ packet: NiimbotPacket,
        attempts: Int,
        delayMilliseconds: Int
    ) async throws {
        var lastError: (any Error)?
        for _ in 0 ..< max(1, attempts) {
            do {
                let response = try await send(packet)
                if response.data.first == 1 { return }
            } catch {
                lastError = error
            }
            try? await Task.sleep(for: .milliseconds(delayMilliseconds))
        }
        throw lastError ?? ProtocolError.printDidNotComplete(pagesPrinted: 0, expected: 1)
    }

    private func awaitCompletion(_ strategy: CompletionStrategy, totalPages: Int) async throws {
        switch strategy {
        case let .statusPoll(pages, interval, timeout):
            try await pollStatus(
                untilPage: pages,
                totalPages: totalPages,
                intervalMilliseconds: interval,
                timeoutMilliseconds: timeout
            )

        case let .pageIndex(pages, timeout):
            try await awaitPageIndex(
                pages: pages, totalPages: totalPages, timeoutMilliseconds: timeout
            )

        case let .printEndPoll(pages, interval, timeout):
            try await pollPrintEnd(
                pages: pages,
                totalPages: totalPages,
                intervalMilliseconds: interval,
                timeoutMilliseconds: timeout
            )

        case let .pageEndAcknowledged(attempts, delay):
            try await sendUntilAcknowledged(
                PacketBuilder.pageEnd(), attempts: attempts, delayMilliseconds: delay
            )
        }
    }

    private func pollStatus(
        untilPage pages: Int,
        totalPages: Int,
        intervalMilliseconds: Int,
        timeoutMilliseconds: Int
    ) async throws {
        // The deadline bounds *silence*, not the whole job. A thirty-copy run
        // legitimately takes far longer than one page's timeout, so every
        // observed advance pushes the deadline out again; only a printer that
        // stops reporting progress is treated as stalled.
        let patience = Duration.milliseconds(timeoutMilliseconds)
        var deadline = ContinuousClock.now + patience
        var lastPage = 0
        var lastProgress = -1

        while ContinuousClock.now < deadline {
            if isCancelled { throw CancellationError() }
            do {
                let status = try await readPrintStatus()
                lastPageProgress = (
                    page: max(1, status.page),
                    print: status.printProgress,
                    feed: status.feedProgress
                )
                emit(
                    .progress(
                        PrintProgress(
                            page: max(1, status.page),
                            totalPages: totalPages,
                            printProgress: status.printProgress,
                            feedProgress: status.feedProgress
                        )
                    )
                )

                let combined = status.page * 1000 + status.printProgress * 10 + status.feedProgress
                if status.page > lastPage || combined > lastProgress {
                    lastPage = max(lastPage, status.page)
                    lastProgress = combined
                    deadline = ContinuousClock.now + patience
                }
                if status.page >= pages { return }
            } catch let error as ProtocolError {
                // A reported fault is terminal; a malformed or missing reply is
                // routine mid-print and simply means "poll again".
                if case .printerReported = error { throw error }
            }
            try await Task.sleep(for: .milliseconds(intervalMilliseconds))
        }
        throw ProtocolError.printDidNotComplete(pagesPrinted: lastPage, expected: pages)
    }

    private func awaitPageIndex(pages: Int, totalPages: Int, timeoutMilliseconds: Int) async throws {
        let deadline = ContinuousClock.now + .milliseconds(timeoutMilliseconds)
        while ContinuousClock.now < deadline {
            if isCancelled { throw CancellationError() }
            let packet = try await waitForUnsolicited(
                [.printerPageIndex], timeout: .milliseconds(timeoutMilliseconds)
            )
            let page = Int(UInt16(bigEndianBytes: packet.data))
            emit(
                .progress(
                    PrintProgress(
                        page: page, totalPages: totalPages, printProgress: 100, feedProgress: 100
                    )
                )
            )
            if page >= pages { return }
        }
        throw ProtocolError.printDidNotComplete(pagesPrinted: 0, expected: pages)
    }

    private func pollPrintEnd(
        pages: Int,
        totalPages: Int,
        intervalMilliseconds: Int,
        timeoutMilliseconds: Int
    ) async throws {
        let deadline = ContinuousClock.now + .milliseconds(timeoutMilliseconds)
        while ContinuousClock.now < deadline {
            if isCancelled { throw CancellationError() }
            let response = try? await send(PacketBuilder.printEnd())
            if response?.data.first == 1 {
                emit(
                    .progress(
                        PrintProgress(
                            page: pages,
                            totalPages: totalPages,
                            printProgress: 100,
                            feedProgress: 100
                        )
                    )
                )
                return
            }
            try await Task.sleep(for: .milliseconds(intervalMilliseconds))
        }
        throw ProtocolError.printDidNotComplete(pagesPrinted: 0, expected: pages)
    }

    /// Wait for a packet the printer sends without being asked.
    private func waitForUnsolicited(
        _ responses: [ResponseCommand],
        timeout: Duration
    ) async throws -> NiimbotPacket {
        let token = UUID()
        return try await withThrowingTaskGroup(of: NiimbotPacket.self) { group in
            group.addTask { [self] in
                try await withCheckedThrowingContinuation { continuation in
                    Task {
                        await self.appendWaiter(
                            Waiter(
                                id: token,
                                responses: responses,
                                catchesErrors: true,
                                continuation: continuation
                            )
                        )
                    }
                }
            }
            group.addTask { [self] in
                try await Task.sleep(for: timeout)
                await self.resumeWaiter(
                    token,
                    throwing: ProtocolError.timeout(command: .printStatus, afterSeconds: 0)
                )
                throw CancellationError()
            }
            guard let result = try await group.next() else {
                throw TransportError.disconnectedUnexpectedly
            }
            group.cancelAll()
            return result
        }
    }

    /// Render, plan and print in one call.
    public func print(
        pages: [PrintPage],
        options: PrintOptions = PrintOptions()
    ) async throws {
        let plan = try PrintPlanner.plan(
            pages: pages,
            model: model,
            protocolVersion: identity.protocolVersion,
            options: options
        )
        try await execute(plan)
    }
}
