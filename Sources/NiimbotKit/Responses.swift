import Foundation

/// Progress of the page currently on the head.
public struct PrintStatus: Hashable, Sendable {
    /// Pages completed so far, counting from zero.
    public let page: Int
    /// Imaging progress for the current page, 0–100.
    public let printProgress: Int
    /// Feed progress for the current page, 0–100.
    public let feedProgress: Int

    public init(page: Int, printProgress: Int, feedProgress: Int) {
        self.page = page
        self.printProgress = printProgress
        self.feedProgress = feedProgress
    }

    /// Whether both phases of the current page have finished.
    public var isPageComplete: Bool { printProgress >= 100 && feedProgress >= 100 }

    /// Parse a ``ResponseCommand/printStatus`` payload.
    ///
    /// The payload is four, eight or ten bytes depending on model. The ten-byte
    /// form carries an error flag that is the only warning some printers give
    /// before stopping mid-job, so it is surfaced as a thrown error rather than
    /// reported as ordinary progress.
    public static func parse(_ data: [UInt8]) throws -> PrintStatus {
        var reader = PayloadReader(data)
        guard reader.canRead(4) else {
            throw ProtocolError.malformedResponse(
                command: .printStatus,
                reason: "print status needs at least 4 bytes, got \(data.count)"
            )
        }
        let page = Int(try reader.readUInt16())
        let printProgress = Int(try reader.readUInt8())
        let feedProgress = Int(try reader.readUInt8())

        if data.count == 10 {
            try reader.skip(2)
            let code = try reader.readUInt8()
            if code != 0 {
                throw ProtocolError.printerReported(
                    PrinterErrorCode(rawValue: code) ?? .dataError
                )
            }
        }

        return PrintStatus(page: page, printProgress: printProgress, feedProgress: feedProgress)
    }
}

/// What a heartbeat told us about the printer's physical state.
///
/// Every field is optional: which ones a printer reports is determined by the
/// length of its heartbeat payload, and no model reports all of them.
public struct HeartbeatData: Hashable, Sendable {
    public var lidClosed: Bool?
    public var paperInserted: Bool?
    public var paperRFIDRead: Bool?
    public var chargeLevel: BatteryChargeLevel?
    public var temperature: Int?
    public var ribbonInserted: Bool?
    public var ribbonRFIDRead: Bool?
    public var wifiRSSI: Int?
    public var lightingErrorCode: Int?
    public var voltageState: Int?

    public init() {}

    /// Models that report the lid bit with the opposite polarity.
    ///
    /// There is no way to detect this from the packet; it is a per-model quirk
    /// found by opening the lid and watching the bit. Without the correction the
    /// app tells a teacher to close a lid that is already closed.
    static let invertedLidModelIDs: Set<UInt16> = [
        512, 514, 513, 2304, 1792, 3584, 5120, 2560, 3840, 4352, 272, 273, 274,
    ]

    /// Parse the `advanced1` dialect, whose layout is keyed on payload length.
    public static func parseAdvanced1(_ data: [UInt8], modelID: UInt16?) throws -> HeartbeatData {
        var reader = PayloadReader(data)
        var info = HeartbeatData()

        switch data.count {
        case 10:
            try reader.skip(8)
            info.lidClosed = try reader.readUInt8() == 0
            info.chargeLevel = BatteryChargeLevel(rawValue: try reader.readUInt8())
        case 13:
            try reader.skip(9)
            info.lidClosed = try reader.readUInt8() == 0
            info.chargeLevel = BatteryChargeLevel(rawValue: try reader.readUInt8())
            info.paperInserted = try reader.readUInt8() == 0
            info.paperRFIDRead = try reader.readUInt8() != 0
        case 19:
            try reader.skip(15)
            info.lidClosed = try reader.readUInt8() == 0
            info.chargeLevel = BatteryChargeLevel(rawValue: try reader.readUInt8())
            info.paperInserted = try reader.readUInt8() == 0
            info.paperRFIDRead = try reader.readUInt8() != 0
        case 20:
            try reader.skip(18)
            info.paperInserted = try reader.readUInt8() == 0
            info.paperRFIDRead = try reader.readUInt8() != 0
        default:
            throw ProtocolError.malformedResponse(
                command: .heartbeatAdvanced1,
                reason: "unrecognised heartbeat payload length \(data.count)"
            )
        }

        if let modelID, invertedLidModelIDs.contains(modelID), let closed = info.lidClosed {
            info.lidClosed = !closed
        }
        return info
    }

    /// Parse the `advanced2` dialect used by protocol 3 and later.
    public static func parseAdvanced2(_ data: [UInt8]) throws -> HeartbeatData {
        guard data.count >= 9 else {
            throw ProtocolError.malformedResponse(
                command: .heartbeatAdvanced2,
                reason: "advanced heartbeat needs at least 9 bytes, got \(data.count)"
            )
        }
        var reader = PayloadReader(data)
        var info = HeartbeatData()
        try reader.skip(2)
        info.chargeLevel = BatteryChargeLevel(rawValue: try reader.readUInt8())
        info.temperature = Int(try reader.readUInt8())
        info.lidClosed = try reader.readUInt8() == 0
        info.paperInserted = try reader.readUInt8() == 0
        info.paperRFIDRead = try reader.readUInt8() != 0
        info.ribbonRFIDRead = try reader.readUInt8() != 0
        info.ribbonInserted = try reader.readUInt8() == 0

        if reader.canRead(2) { info.wifiRSSI = Int(Int16(bitPattern: try reader.readUInt16())) }
        if reader.canRead(2) {
            try reader.skip(1)
            info.lightingErrorCode = Int(try reader.readUInt8())
        }
        if reader.canRead(1) { info.voltageState = Int(try reader.readUInt8()) }
        return info
    }

    /// Conditions that would stop a print, as machine-readable reasons.
    public var blockingConditions: [PrinterErrorCode] {
        var reasons: [PrinterErrorCode] = []
        if lidClosed == false { reasons.append(.coverOpen) }
        if paperInserted == false { reasons.append(.outOfPaper) }
        if chargeLevel == .empty { reasons.append(.lowBattery) }
        return reasons
    }

    /// Whether a print can be attempted right now.
    public var isReadyToPrint: Bool { blockingConditions.isEmpty }
}

/// What the NFC tag on a label roll or ribbon says.
public struct RFIDInfo: Hashable, Sendable {
    public let tagPresent: Bool
    public let uuid: String
    public let barcode: String
    public let serialNumber: String
    /// Labels the roll started with, or `-1` when unknown.
    public let totalLabels: Int
    /// Labels consumed, or `-1` when unknown.
    public let usedLabels: Int
    public let consumableType: LabelType
    public let capacity: Int?

    public init(
        tagPresent: Bool,
        uuid: String = "",
        barcode: String = "",
        serialNumber: String = "",
        totalLabels: Int = -1,
        usedLabels: Int = -1,
        consumableType: LabelType = .invalid,
        capacity: Int? = nil
    ) {
        self.tagPresent = tagPresent
        self.uuid = uuid
        self.barcode = barcode
        self.serialNumber = serialNumber
        self.totalLabels = totalLabels
        self.usedLabels = usedLabels
        self.consumableType = consumableType
        self.capacity = capacity
    }

    /// Labels left on the roll, when both counts are known.
    public var remainingLabels: Int? {
        guard totalLabels >= 0, usedLabels >= 0 else { return nil }
        return max(0, totalLabels - usedLabels)
    }

    /// Fraction of the roll consumed, in `0...1`.
    public var usedFraction: Double? {
        guard totalLabels > 0, usedLabels >= 0 else { return nil }
        return min(1, Double(usedLabels) / Double(totalLabels))
    }

    /// The stock size printed on the roll's barcode, in millimetres.
    ///
    /// NIIMBOT rolls carry their size in the barcode, in forms like `50*30`,
    /// `50x30-210` or `D50X30`. There is no field for it in the protocol, so
    /// this is a read of a human-facing string and is deliberately cautious:
    /// anything outside plausible stock dimensions is treated as a false
    /// positive and reported as unknown rather than guessed at.
    public var labelSizeMillimetres: (width: Double, height: Double)? {
        let plausible = 5.0 ... 250.0
        var digits: [Double] = []
        var current = ""
        var sawSeparator = false

        func flush() {
            if let value = Double(current) { digits.append(value) }
            current = ""
        }

        for character in barcode {
            if character.isNumber {
                current.append(character)
            } else if "*xX×".contains(character), !current.isEmpty, digits.isEmpty {
                flush()
                sawSeparator = true
            } else {
                if sawSeparator, !current.isEmpty { break }
                flush()
                if !sawSeparator { digits.removeAll() }
            }
        }
        flush()

        guard sawSeparator, digits.count >= 2 else { return nil }
        let (width, height) = (digits[0], digits[1])
        guard plausible.contains(width), plausible.contains(height) else { return nil }
        return (width, height)
    }

    /// Parse an RFID payload. A single byte means no tag is present.
    public static func parse(_ data: [UInt8]) throws -> RFIDInfo {
        guard data.count > 1 else { return RFIDInfo(tagPresent: false) }

        var reader = PayloadReader(data)
        let uuid = try reader.readBytes(8).hexString(separator: "")
        let barcode = try reader.readLengthPrefixedString()
        let serial = try reader.readLengthPrefixedString()
        let total = Int(try reader.readUInt16())
        let used = Int(try reader.readUInt16())
        let type = LabelType(rawValue: try reader.readUInt8()) ?? .invalid
        let capacity = reader.canRead(2) ? Int(try reader.readUInt16()) : nil

        return RFIDInfo(
            tagPresent: true,
            uuid: uuid,
            barcode: barcode,
            serialNumber: serial,
            totalLabels: total,
            usedLabels: used,
            consumableType: type,
            capacity: capacity
        )
    }
}

/// The result of ``RequestCommand/printerStatusData``.
public struct PrinterStatusData: Hashable, Sendable {
    public let supportsColor: Bool
    /// Negotiated protocol version, which selects the print family and heartbeat dialect.
    public let protocolVersion: Int

    public init(supportsColor: Bool, protocolVersion: Int) {
        self.supportsColor = supportsColor
        self.protocolVersion = protocolVersion
    }

    /// Parse a status payload.
    ///
    /// The version is encoded as a two-byte decimal — bytes `2` and `4` mean
    /// "2.04" — and mapped onto the small set of behavioural versions the print
    /// planner distinguishes. Payloads too short to carry it report version 0,
    /// which selects the conservative flow.
    public static func parse(_ data: [UInt8]) -> PrinterStatusData {
        guard data.count > 12 else {
            return PrinterStatusData(supportsColor: false, protocolVersion: 0)
        }
        let colour = data[10] != 0
        let encoded = Int(data[11]) * 100 + Int(data[12])
        let version: Int = if encoded >= 204, encoded < 300 {
            3
        } else if encoded >= 302 {
            5
        } else if encoded >= 300 {
            4
        } else {
            0
        }
        return PrinterStatusData(supportsColor: colour, protocolVersion: version)
    }
}

/// Everything learned about a printer during connection.
public struct PrinterIdentity: Hashable, Sendable {
    public var connectResult: ConnectResult?
    public var protocolVersion: Int?
    public var modelID: UInt16?
    public var serialNumber: String?
    public var bluetoothAddress: String?
    public var chargeLevel: BatteryChargeLevel?
    public var autoShutdownTime: AutoShutdownTime?
    public var labelType: LabelType?
    public var softwareVersion: String?
    public var hardwareVersion: String?
    public var supportsColor: Bool?

    public init() {}

    /// The registry entry for this printer, or the generic profile.
    public func modelInfo(registry: PrinterModelRegistry = .shared) -> PrinterModelInfo {
        guard let modelID else { return .generic(id: 0) }
        return registry.model(forID: modelID)
    }
}

/// Failures originating in the protocol layer rather than the transport.
public enum ProtocolError: Error, Hashable, Sendable {
    /// The printer reported a named fault.
    case printerReported(PrinterErrorCode)
    /// The printer answered, but not in a shape this build can read.
    case malformedResponse(command: ResponseCommand, reason: String)
    /// The printer does not implement the command.
    case notSupported(RequestCommand)
    /// No answer within the allotted time.
    case timeout(command: RequestCommand, afterSeconds: Double)
    /// A page was still unfinished when the job's deadline passed.
    case printDidNotComplete(pagesPrinted: Int, expected: Int)
    /// Asked to print more pages than the job declared.
    case tooManyPages(attempted: Int, declared: Int)
    /// The design does not fit the head.
    case imageTooWide(columns: Int, printheadPixels: Int)
}

extension ProtocolError: CustomStringConvertible {
    public var description: String {
        switch self {
        case let .printerReported(code):
            "printer reported \(code.identifier) (0x\(code.rawValue.hexString()))"
        case let .malformedResponse(command, reason):
            "malformed \(command) response: \(reason)"
        case let .notSupported(command):
            "printer does not support \(command)"
        case let .timeout(command, seconds):
            "no response to \(command) after \(seconds)s"
        case let .printDidNotComplete(printed, expected):
            "print stopped after \(printed) of \(expected) pages"
        case let .tooManyPages(attempted, declared):
            "job declared \(declared) pages but tried to print \(attempted)"
        case let .imageTooWide(columns, head):
            "design is \(columns) dots wide, print head is \(head)"
        }
    }
}
