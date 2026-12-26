import Foundation
import NiimbotKit

/// A bidirectional byte pipe to a printer.
///
/// Deliberately narrow: connect, send bytes, receive bytes, disconnect. Framing,
/// retries and the protocol itself all live above this, which is what lets the
/// entire client be tested against an in-process simulator that implements this
/// same four-method contract.
public protocol PrinterTransport: Sendable {
    /// Human-readable name for logs and the UI.
    var displayName: String { get }

    /// A stable identifier for this endpoint, used to remember a printer between launches.
    var identifier: String { get }

    /// Largest payload a single write may carry.
    ///
    /// BLE negotiates this; anything larger must be split by the caller. Bitmap
    /// rows for a wide print head exceed the default 20-byte MTU, so this is
    /// consulted on every send rather than assumed.
    var maximumWriteSize: Int { get async }

    var isConnected: Bool { get async }

    func connect() async throws
    func disconnect() async

    /// Send bytes, splitting them across writes if needed.
    func send(_ bytes: [UInt8]) async throws

    /// Bytes as they arrive, in receipt order.
    ///
    /// Exactly one consumer is expected; the session owns it.
    func incomingBytes() async -> AsyncStream<[UInt8]>
}

/// Failures at the wire level, below the protocol.
public enum TransportError: Error, Hashable, Sendable {
    case notConnected
    case connectionFailed(String)
    case disconnectedUnexpectedly
    case writeFailed(String)
    case bluetoothUnavailable(BluetoothAvailability)
    case deviceNotFound(String)
    /// No NIIMBOT service and characteristic on the peripheral.
    case noCompatibleService
    case connectionTimedOut(afterSeconds: Double)
}

extension TransportError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .notConnected: "not connected to a printer"
        case let .connectionFailed(reason): "could not connect: \(reason)"
        case .disconnectedUnexpectedly: "the printer disconnected"
        case let .writeFailed(reason): "write failed: \(reason)"
        case let .bluetoothUnavailable(state): "Bluetooth unavailable: \(state)"
        case let .deviceNotFound(id): "no printer matching \(id)"
        case .noCompatibleService: "this device does not expose a NIIMBOT service"
        case let .connectionTimedOut(seconds): "connection timed out after \(seconds)s"
        }
    }
}

/// Why Bluetooth cannot be used right now.
///
/// Distinguished because the remedies differ completely: "turn Bluetooth on" is
/// something a teacher can act on in five seconds, "this device has no
/// Bluetooth radio" never is, and conflating them wastes their time.
public enum BluetoothAvailability: String, Hashable, Sendable {
    case unknown
    case resetting
    case unsupported
    case unauthorized
    case poweredOff
    case poweredOn

    public var isUsable: Bool { self == .poweredOn }
}
