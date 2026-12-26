#if canImport(CoreBluetooth)
import CoreBluetooth
import Foundation
import NiimbotKit
import Synchronization

/// The connection to one peripheral: GATT discovery, writes, and notifications.
///
/// Owned by ``BluetoothStack``, which routes central-manager callbacks here.
///
/// Concurrency rule, and the reason this class is `@unchecked Sendable`: every
/// CoreBluetooth object — the peripheral, its services, its characteristics — is
/// touched only on the stack's serial queue. Nothing from CoreBluetooth is ever
/// stored where another task can reach it. What crosses the boundary is plain
/// data: `Bool`, `Int`, `[UInt8]`, and continuations, all held in a mutex.
final class PeripheralLink: NSObject, @unchecked Sendable {
    private let peripheral: CBPeripheral
    private unowned let stack: BluetoothStack
    private let queue: DispatchQueue

    /// Queue-confined. Never read or written off `queue`.
    private var channel: CBCharacteristic?

    /// Plain data shared with the async world.
    private struct State {
        var isReady = false
        var maximumWriteSize = 20
        var connectWaiters: [CheckedContinuation<Void, any Error>] = []
        var byteContinuations: [UUID: AsyncStream<[UInt8]>.Continuation] = [:]
        var servicesRemaining = 0
        var didFindChannel = false
    }

    private let state = Mutex(State())

    let displayName: String
    let identifier: UUID

    var isReady: Bool { state.withLock { $0.isReady } }

    /// The most bytes one write may carry.
    ///
    /// BLE writes without response have no flow control, so exceeding the
    /// negotiated maximum silently drops the write and the page comes out with
    /// missing rows. Cached from the queue after the link is established.
    var maximumWriteSize: Int { state.withLock { $0.maximumWriteSize } }

    init(peripheral: CBPeripheral, stack: BluetoothStack, queue: DispatchQueue) {
        self.peripheral = peripheral
        self.stack = stack
        self.queue = queue
        displayName = peripheral.name ?? "NIIMBOT printer"
        identifier = peripheral.identifier
        super.init()
    }

    // MARK: - Connection

    func connect(timeout: Duration) async throws {
        if isReady { return }

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { [self] in
                try await withCheckedThrowingContinuation { continuation in
                    let alreadyReady = state.withLock { state -> Bool in
                        if state.isReady { return true }
                        state.connectWaiters.append(continuation)
                        return false
                    }
                    if alreadyReady {
                        continuation.resume()
                    } else {
                        stack.connect(self.peripheral)
                    }
                }
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw TransportError.connectionTimedOut(
                    afterSeconds: Double(timeout.components.seconds)
                )
            }
            try await group.next()
            group.cancelAll()
        }
    }

    func disconnect() {
        stack.cancelConnection(peripheral)
        queue.async { [self] in channel = nil }
        state.withLock { $0.isReady = false }
        finishWaiters(with: nil)
    }

    func handleConnected() {
        // Called on `queue` by the central manager.
        channel = nil
        state.withLock { state in
            state.didFindChannel = false
            state.servicesRemaining = 0
        }
        peripheral.discoverServices(nil)
    }

    func handleConnectionFailed(_ reason: String) {
        finishWaiters(with: TransportError.connectionFailed(reason))
    }

    func handleDisconnected() {
        channel = nil
        let continuations = state.withLock { state -> [AsyncStream<[UInt8]>.Continuation] in
            state.isReady = false
            let observers = Array(state.byteContinuations.values)
            state.byteContinuations.removeAll()
            return observers
        }
        for continuation in continuations { continuation.finish() }
        finishWaiters(with: TransportError.disconnectedUnexpectedly)
    }

    private func finishWaiters(with error: (any Error)?) {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, any Error>] in
            defer { state.connectWaiters.removeAll() }
            return state.connectWaiters
        }
        for waiter in waiters {
            if let error { waiter.resume(throwing: error) } else { waiter.resume() }
        }
    }

    // MARK: - Data

    func incomingBytes() -> AsyncStream<[UInt8]> {
        let (stream, continuation) = AsyncStream<[UInt8]>.makeStream(
            bufferingPolicy: .bufferingNewest(1024)
        )
        let token = UUID()
        state.withLock { $0.byteContinuations[token] = continuation }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.byteContinuations.removeValue(forKey: token) }
        }
        return stream
    }

    /// Write bytes, split to the negotiated maximum, on the CoreBluetooth queue.
    func send(_ bytes: [UInt8]) async throws {
        guard isReady else { throw TransportError.notConnected }
        let limit = maximumWriteSize

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async { [self] in
                guard let channel else {
                    continuation.resume(throwing: TransportError.notConnected)
                    return
                }
                var offset = 0
                while offset < bytes.count {
                    let end = min(offset + limit, bytes.count)
                    peripheral.writeValue(
                        Data(bytes[offset ..< end]),
                        for: channel,
                        type: .withoutResponse
                    )
                    offset = end
                }
                continuation.resume()
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension PeripheralLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        if let error {
            finishWaiters(with: TransportError.connectionFailed(error.localizedDescription))
            return
        }
        let services = peripheral.services ?? []
        guard !services.isEmpty else {
            finishWaiters(with: TransportError.noCompatibleService)
            return
        }

        // Prefer the known NIIMBOT service, but enumerate everything: several
        // models expose the same characteristic under a vendor-specific service
        // whose UUID differs between firmware revisions.
        let ordered = services.sorted { lhs, _ in
            lhs.uuid == BluetoothStack.niimbotServiceUUID
        }
        state.withLock { $0.servicesRemaining = ordered.count }
        for service in ordered {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: (any Error)?
    ) {
        // The NIIMBOT channel is whichever characteristic can both notify and
        // accept writes without a response. Matching on behaviour rather than on
        // a UUID is what makes one code path work across the whole product line.
        let match = (service.characteristics ?? []).first {
            $0.properties.contains(.notify) && $0.properties.contains(.writeWithoutResponse)
        }

        var claimed = false
        var exhausted = false
        state.withLock { state in
            state.servicesRemaining = max(0, state.servicesRemaining - 1)
            if match != nil, !state.didFindChannel {
                state.didFindChannel = true
                claimed = true
            } else {
                exhausted = state.servicesRemaining == 0 && !state.didFindChannel
            }
        }

        if claimed, let match {
            channel = match
            state.withLock {
                $0.maximumWriteSize = max(20, peripheral.maximumWriteValueLength(for: .withoutResponse))
            }
            peripheral.setNotifyValue(true, for: match)
        } else if exhausted {
            finishWaiters(with: TransportError.noCompatibleService)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        if let error {
            finishWaiters(with: TransportError.connectionFailed(error.localizedDescription))
            return
        }
        guard characteristic.isNotifying else { return }
        state.withLock { $0.isReady = true }
        finishWaiters(with: nil)
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: (any Error)?
    ) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
        let bytes = [UInt8](data)
        let observers = state.withLock { Array($0.byteContinuations.values) }
        for observer in observers { observer.yield(bytes) }
    }
}

/// A ``PrinterTransport`` over Bluetooth Low Energy.
public struct BLEPrinterTransport: PrinterTransport {
    private let link: PeripheralLink
    private let connectTimeout: Duration

    public let displayName: String
    public let identifier: String

    /// Wrap a peripheral known to ``BluetoothStack``.
    ///
    /// - Returns: `nil` if the system no longer knows the peripheral, which
    ///   happens when it has been powered off since the scan that found it.
    public init?(peripheralID: UUID, connectTimeout: Duration = .seconds(15)) {
        guard let link = BluetoothStack.shared.link(for: peripheralID) else { return nil }
        self.link = link
        self.connectTimeout = connectTimeout
        displayName = link.displayName
        identifier = peripheralID.uuidString
    }

    /// Find a printer by identifier, scanning for it if the system has forgotten it.
    public static func locate(
        peripheralID: UUID,
        scanTimeout: Duration = .seconds(15),
        connectTimeout: Duration = .seconds(15)
    ) async throws -> BLEPrinterTransport {
        if let transport = BLEPrinterTransport(
            peripheralID: peripheralID, connectTimeout: connectTimeout
        ) {
            return transport
        }
        _ = await BluetoothStack.shared.discoverPeripheral(id: peripheralID, timeout: scanTimeout)
        guard let transport = BLEPrinterTransport(
            peripheralID: peripheralID, connectTimeout: connectTimeout
        ) else {
            throw TransportError.deviceNotFound(peripheralID.uuidString)
        }
        return transport
    }

    public var maximumWriteSize: Int {
        get async { link.maximumWriteSize }
    }

    public var isConnected: Bool {
        get async { link.isReady }
    }

    public func connect() async throws {
        let availability = await BluetoothStack.shared.waitUntilReady()
        guard availability.isUsable else {
            throw TransportError.bluetoothUnavailable(availability)
        }
        try await link.connect(timeout: connectTimeout)
    }

    public func disconnect() async {
        link.disconnect()
    }

    public func send(_ bytes: [UInt8]) async throws {
        try await link.send(bytes)
    }

    public func incomingBytes() async -> AsyncStream<[UInt8]> {
        link.incomingBytes()
    }
}
#endif
