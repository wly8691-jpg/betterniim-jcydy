#if canImport(CoreBluetooth)
import CoreBluetooth
import Foundation
import NiimbotKit
import Synchronization

/// A printer seen while scanning.
public struct DiscoveredPrinter: Hashable, Sendable, Identifiable {
    /// CoreBluetooth's per-host identifier for the peripheral.
    public let id: UUID
    /// The advertised name, e.g. `B1-H927130065`.
    public let name: String
    /// Signal strength in dBm; larger is closer.
    public let rssi: Int
    /// The registry entry guessed from the advertised name, if any.
    public let modelGuess: PrinterModelInfo?
    /// Whether the peripheral advertised the NIIMBOT service outright.
    public let advertisesNiimbotService: Bool

    public init(
        id: UUID,
        name: String,
        rssi: Int,
        modelGuess: PrinterModelInfo?,
        advertisesNiimbotService: Bool
    ) {
        self.id = id
        self.name = name
        self.rssi = rssi
        self.modelGuess = modelGuess
        self.advertisesNiimbotService = advertisesNiimbotService
    }

    /// Rough distance band, for sorting a scan list a teacher reads at a glance.
    public var signalBars: Int {
        switch rssi {
        case (-55)...: 4
        case (-67) ..< (-55): 3
        case (-80) ..< (-67): 2
        default: 1
        }
    }
}

/// The single CoreBluetooth central shared by scanning and every connection.
///
/// CoreBluetooth expects one central manager per process to own the radio.
/// Everything funnels through here: `CBCentralManager` and `CBPeripheral`
/// delegate callbacks arrive on a private serial queue, state lives behind a
/// mutex, and the async surface is built from continuations resumed outside the
/// lock.
public final class BluetoothStack: NSObject, @unchecked Sendable {
    /// The NIIMBOT GATT service. Not every model advertises it, so it is used as
    /// a hint for discovery and a preference during service resolution rather
    /// than as a hard filter.
    // CBUUID is immutable in practice but not marked Sendable. It is only ever
    // compared against, never mutated.
    nonisolated(unsafe) public static let niimbotServiceUUID = CBUUID(
        string: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"
    )

    public static let shared = BluetoothStack()

    private let queue = DispatchQueue(label: "place.slop.betterniim.bluetooth", qos: .userInitiated)

    private struct State {
        var availability: BluetoothAvailability = .unknown
        var isScanning = false
        var discovered: [UUID: DiscoveredPrinter] = [:]
        var scanContinuations: [UUID: AsyncStream<DiscoveredPrinter>.Continuation] = [:]
        var availabilityContinuations: [UUID: AsyncStream<BluetoothAvailability>.Continuation] = [:]
        var powerOnWaiters: [CheckedContinuation<BluetoothAvailability, Never>] = []
        var links: [UUID: PeripheralLink] = [:]
    }

    private let state = Mutex(State())
    private var central: CBCentralManager!

    override private init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: queue)
    }

    // MARK: - Availability

    public var availability: BluetoothAvailability {
        state.withLock { $0.availability }
    }

    /// Availability as it changes, starting with the current value.
    public func availabilityUpdates() -> AsyncStream<BluetoothAvailability> {
        let (stream, continuation) = AsyncStream<BluetoothAvailability>.makeStream()
        let token = UUID()
        let current = state.withLock { state -> BluetoothAvailability in
            state.availabilityContinuations[token] = continuation
            return state.availability
        }
        continuation.yield(current)
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.availabilityContinuations.removeValue(forKey: token) }
        }
        return stream
    }

    /// Wait until the radio is usable, or return the reason it will never be.
    ///
    /// A freshly created central manager reports `.unknown` for a moment before
    /// its real state arrives, so callers that skip this see a spurious
    /// "Bluetooth is off" on every cold launch.
    @discardableResult
    public func waitUntilReady(timeout: Duration = .seconds(5)) async -> BluetoothAvailability {
        let current = availability
        if current != .unknown && current != .resetting { return current }

        return await withTaskGroup(of: BluetoothAvailability?.self) { group in
            group.addTask { [self] in
                await withCheckedContinuation { continuation in
                    let resolved = state.withLock { state -> BluetoothAvailability? in
                        if state.availability != .unknown, state.availability != .resetting {
                            return state.availability
                        }
                        state.powerOnWaiters.append(continuation)
                        return nil
                    }
                    if let resolved { continuation.resume(returning: resolved) }
                }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? self.availability
        }
    }

    // MARK: - Scanning

    /// Start scanning and receive printers as they are seen.
    ///
    /// Scanning stops automatically when the last consumer of the returned
    /// stream goes away, which keeps a forgotten scan from draining a teacher's
    /// iPad battery for the rest of the day.
    public func scan() -> AsyncStream<DiscoveredPrinter> {
        let (stream, continuation) = AsyncStream<DiscoveredPrinter>.makeStream()
        let token = UUID()

        let existing = state.withLock { state -> [DiscoveredPrinter] in
            state.scanContinuations[token] = continuation
            return Array(state.discovered.values)
        }
        for printer in existing { continuation.yield(printer) }

        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            let shouldStop = state.withLock { state -> Bool in
                state.scanContinuations.removeValue(forKey: token)
                return state.scanContinuations.isEmpty
            }
            if shouldStop { stopScanning() }
        }

        Task { [weak self] in
            guard let self else { return }
            let readiness = await waitUntilReady()
            guard readiness.isUsable else {
                continuation.finish()
                return
            }
            startScanning()
        }

        return stream
    }

    /// Scan for a bounded time, then finish the stream.
    ///
    /// The open-ended ``scan()`` never completes on its own, which is right for
    /// a discovery sheet the user closes but wrong everywhere else — a caller
    /// that just wants "whatever is nearby" would otherwise hang forever when
    /// nothing is.
    public func scan(for duration: Duration) -> AsyncStream<DiscoveredPrinter> {
        let source = scan()
        let (stream, continuation) = AsyncStream<DiscoveredPrinter>.makeStream()

        let task = Task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    for await printer in source { continuation.yield(printer) }
                }
                group.addTask {
                    try? await Task.sleep(for: duration)
                }
                await group.next()
                group.cancelAll()
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private func startScanning() {
        let shouldStart = state.withLock { state -> Bool in
            guard !state.isScanning else { return false }
            state.isScanning = true
            return true
        }
        guard shouldStart else { return }
        // Scanning without a service filter: several models never advertise the
        // NIIMBOT service UUID, and filtering on it makes them invisible.
        // Candidates are then narrowed by advertised name.
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    /// Stop scanning. Safe to call when not scanning.
    public func stopScanning() {
        let wasScanning = state.withLock { state -> Bool in
            defer { state.isScanning = false }
            return state.isScanning
        }
        guard wasScanning else { return }
        central.stopScan()
    }

    /// Discard remembered scan results.
    public func clearDiscoveries() {
        state.withLock { $0.discovered.removeAll() }
    }

    /// Printers seen so far in this process.
    public var discoveredPrinters: [DiscoveredPrinter] {
        state.withLock { Array($0.discovered.values) }.sorted { $0.rssi > $1.rssi }
    }

    // MARK: - Connections

    /// The link for a peripheral, creating it if this is the first use.
    func link(for id: UUID) -> PeripheralLink? {
        let existing = state.withLock { $0.links[id] }
        if let existing { return existing }

        // `retrievePeripherals` resolves a peripheral the system already knows,
        // which is what makes reconnecting to a remembered printer instant
        // rather than requiring another scan.
        guard let peripheral = central.retrievePeripherals(withIdentifiers: [id]).first else {
            return nil
        }
        let link = PeripheralLink(peripheral: peripheral, stack: self, queue: queue)
        peripheral.delegate = link
        state.withLock { $0.links[id] = link }
        return link
    }

    /// Find a peripheral by scanning, for one not yet known to the system.
    func discoverPeripheral(id: UUID, timeout: Duration) async -> PeripheralLink? {
        if let link = link(for: id) { return link }

        for await printer in scan() where printer.id == id {
            break
        }
        return link(for: id)
    }

    func connect(_ peripheral: CBPeripheral) {
        central.connect(peripheral, options: nil)
    }

    func cancelConnection(_ peripheral: CBPeripheral) {
        central.cancelPeripheralConnection(peripheral)
    }
}

// MARK: - CBCentralManagerDelegate

extension BluetoothStack: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let availability: BluetoothAvailability = switch central.state {
        case .poweredOn: .poweredOn
        case .poweredOff: .poweredOff
        case .unauthorized: .unauthorized
        case .unsupported: .unsupported
        case .resetting: .resetting
        default: .unknown
        }

        let (waiters, observers) = state.withLock { state -> ([CheckedContinuation<BluetoothAvailability, Never>], [AsyncStream<BluetoothAvailability>.Continuation]) in
            state.availability = availability
            let settled = availability != .unknown && availability != .resetting
            let waiters = settled ? state.powerOnWaiters : []
            if settled { state.powerOnWaiters.removeAll() }
            return (waiters, Array(state.availabilityContinuations.values))
        }

        for waiter in waiters { waiter.resume(returning: availability) }
        for observer in observers { observer.yield(availability) }

        if availability == .poweredOn {
            let shouldResume = state.withLock { !$0.scanContinuations.isEmpty && !$0.isScanning }
            if shouldResume { startScanning() }
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisedName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name
        guard let name = advertisedName, !name.isEmpty else { return }

        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let advertisesService = services.contains(BluetoothStack.niimbotServiceUUID)
        let modelGuess = PrinterModelRegistry.shared.model(matchingAdvertisedName: name)

        // Keep anything that either advertises the NIIMBOT service or whose name
        // begins with a known model. Both tests are needed: the B1 does not
        // advertise the service, and some clones report a bare MAC as a name.
        guard advertisesService || modelGuess != nil else { return }

        let printer = DiscoveredPrinter(
            id: peripheral.identifier,
            name: name,
            rssi: RSSI.intValue,
            modelGuess: modelGuess,
            advertisesNiimbotService: advertisesService
        )

        let observers = state.withLock { state -> [AsyncStream<DiscoveredPrinter>.Continuation] in
            state.discovered[peripheral.identifier] = printer
            if state.links[peripheral.identifier] == nil {
                let link = PeripheralLink(peripheral: peripheral, stack: self, queue: self.queue)
                peripheral.delegate = link
                state.links[peripheral.identifier] = link
            }
            return Array(state.scanContinuations.values)
        }
        for observer in observers { observer.yield(printer) }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        state.withLock { $0.links[peripheral.identifier] }?.handleConnected()
    }

    public func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: (any Error)?
    ) {
        state.withLock { $0.links[peripheral.identifier] }?
            .handleConnectionFailed(error?.localizedDescription ?? "unknown reason")
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: (any Error)?
    ) {
        state.withLock { $0.links[peripheral.identifier] }?.handleDisconnected()
    }
}
#endif
