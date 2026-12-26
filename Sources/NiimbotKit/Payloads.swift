import Foundation

/// The kind of stock loaded in the printer.
///
/// This is what the printer uses to decide how to find the start of the next
/// label: an optical gap, a printed black mark, or nothing at all. Choosing
/// wrongly is the single most common cause of a label that prints half on one
/// sticker and half on the next.
public enum LabelType: UInt8, CaseIterable, Sendable, Codable {
    case invalid = 0
    /// Die-cut labels separated by a translucent gap. The default for most rolls.
    case withGaps = 1
    /// Stock with a printed black registration mark on the back.
    case black = 2
    /// Continuous tape with no label boundary; the printer cuts wherever asked.
    case continuous = 3
    /// Perforated but not die-cut.
    case perforated = 4
    /// Clear stock, which the gap sensor reads differently from paper.
    case transparent = 5
    /// Rigid PVC tag stock, used by the P-series.
    case pvcTag = 6
    /// Black mark plus gap, on stock that has both.
    case blackMarkGap = 10
    /// Heat-shrink tubing for cable labelling.
    case heatShrinkTube = 11

    /// A stable, non-localized identifier for this type.
    ///
    /// The UI layer maps these to translated names; keeping the mapping keyed
    /// on a string rather than the raw value means a new label type shows up as
    /// a missing translation rather than as the wrong label type.
    public var identifier: String {
        switch self {
        case .invalid: "invalid"
        case .withGaps: "withGaps"
        case .black: "black"
        case .continuous: "continuous"
        case .perforated: "perforated"
        case .transparent: "transparent"
        case .pvcTag: "pvcTag"
        case .blackMarkGap: "blackMarkGap"
        case .heatShrinkTube: "heatShrinkTube"
        }
    }
}

/// Which field ``RequestCommand/printerInfo`` should return.
public enum PrinterInfoType: UInt8, CaseIterable, Sendable {
    case density = 1
    case speed = 2
    case labelType = 3
    case language = 6
    case autoShutdownTime = 7
    /// The model identifier, matched against ``PrinterModelRegistry``.
    case printerModelID = 8
    case softwareVersion = 9
    case batteryChargeLevel = 10
    case serialNumber = 11
    case hardwareVersion = 12
    case bluetoothAddress = 13
    case printMode = 14
    case area = 15
}

/// Which heartbeat dialect to ask for.
///
/// Printers answer a heartbeat with a payload whose length, not whose command
/// byte, determines the layout. Asking for the wrong dialect gets a reply that
/// parses but reports nonsense, so ``PrinterSession`` picks by protocol version.
public enum HeartbeatType: UInt8, CaseIterable, Sendable {
    case advanced1 = 1
    case basic = 2
    case unknown = 3
    case advanced2 = 4
}

/// How long the printer waits before powering itself off.
///
/// The firmware exposes four slots whose real durations differ per model, which
/// is why these are named by slot rather than by minutes.
public enum AutoShutdownTime: UInt8, CaseIterable, Sendable, Codable {
    /// Usually 15 minutes.
    case slot1 = 1
    /// Usually 30 minutes.
    case slot2 = 2
    /// 45 or 60 minutes depending on model.
    case slot3 = 3
    /// 60 minutes or never, depending on model.
    case slot4 = 4
}

/// Battery level, reported in quarters.
public enum BatteryChargeLevel: UInt8, CaseIterable, Sendable, Codable, Comparable {
    case empty = 0
    case quarter = 1
    case half = 2
    case threeQuarters = 3
    case full = 4

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Charge as a fraction, for progress indicators.
    public var fraction: Double { Double(rawValue) / 4.0 }
}

/// The printer's answer to ``RequestCommand/connect``.
public enum ConnectResult: UInt8, Sendable {
    case disconnected = 0
    case connected = 1
    /// Newer firmware; implies protocol version 1.
    case connectedNew = 2
    /// Newest firmware; the exact protocol version needs a follow-up status query.
    case connectedV3 = 3
    case firmwareErrors = 90

    /// The protocol version this result implies without a further query.
    ///
    /// ``connectedV3`` returns `nil` because its version can only be read from
    /// ``RequestCommand/printerStatusData``.
    public var impliedProtocolVersion: Int? {
        switch self {
        case .connectedNew: 1
        case .connectedV3: nil
        default: 0
        }
    }
}

/// Failure reported by the printer in a ``ResponseCommand/printError`` packet.
///
/// The raw values are the firmware's own; ``identifier`` gives a stable key the
/// UI translates, and ``isUserRecoverable`` decides whether BetterNiim offers a
/// "try again" button or tells the teacher to change something first.
public enum PrinterErrorCode: UInt8, CaseIterable, Sendable {
    case coverOpen = 0x01
    case outOfPaper = 0x02
    case lowBattery = 0x03
    case batteryException = 0x04
    case userCancelled = 0x05
    case dataError = 0x06
    case overheat = 0x07
    case paperOutException = 0x08
    case printerBusy = 0x09
    case noPrintHead = 0x0A
    case temperatureLow = 0x0B
    case printHeadLoose = 0x0C
    case noRibbon = 0x0D
    case wrongRibbon = 0x0E
    case usedRibbon = 0x0F
    case wrongPaper = 0x10
    case setPaperFailed = 0x11
    case setPrintModeFailed = 0x12
    case setPrintDensityFailed = 0x13
    case writeRFIDFailed = 0x14
    case setMarginFailed = 0x15
    case communicationException = 0x16
    case disconnected = 0x17
    case canvasParameterError = 0x18
    case rotationParameterException = 0x19
    case jsonParameterException = 0x1A
    case abnormalPaperOutput = 0x1B
    case checkPaper = 0x1C
    case rfidTagNotWritten = 0x1D
    case densityNotSupported = 0x1E
    case printModeNotSupported = 0x1F
    case labelMaterialError = 0x20
    case labelMaterialNotSupported = 0x21
    case rfidWriteNotSupported = 0x22
    case illegalPage = 0x32
    case illegalRibbonPage = 0x33
    case receiveDataTimeout = 0x34
    case nonDedicatedRibbon = 0x35

    /// A stable key the UI turns into translated, teacher-readable advice.
    public var identifier: String {
        switch self {
        case .coverOpen: "coverOpen"
        case .outOfPaper: "outOfPaper"
        case .lowBattery: "lowBattery"
        case .batteryException: "batteryException"
        case .userCancelled: "userCancelled"
        case .dataError: "dataError"
        case .overheat: "overheat"
        case .paperOutException: "paperOutException"
        case .printerBusy: "printerBusy"
        case .noPrintHead: "noPrintHead"
        case .temperatureLow: "temperatureLow"
        case .printHeadLoose: "printHeadLoose"
        case .noRibbon: "noRibbon"
        case .wrongRibbon: "wrongRibbon"
        case .usedRibbon: "usedRibbon"
        case .wrongPaper: "wrongPaper"
        case .setPaperFailed: "setPaperFailed"
        case .setPrintModeFailed: "setPrintModeFailed"
        case .setPrintDensityFailed: "setPrintDensityFailed"
        case .writeRFIDFailed: "writeRFIDFailed"
        case .setMarginFailed: "setMarginFailed"
        case .communicationException: "communicationException"
        case .disconnected: "disconnected"
        case .canvasParameterError: "canvasParameterError"
        case .rotationParameterException: "rotationParameterException"
        case .jsonParameterException: "jsonParameterException"
        case .abnormalPaperOutput: "abnormalPaperOutput"
        case .checkPaper: "checkPaper"
        case .rfidTagNotWritten: "rfidTagNotWritten"
        case .densityNotSupported: "densityNotSupported"
        case .printModeNotSupported: "printModeNotSupported"
        case .labelMaterialError: "labelMaterialError"
        case .labelMaterialNotSupported: "labelMaterialNotSupported"
        case .rfidWriteNotSupported: "rfidWriteNotSupported"
        case .illegalPage: "illegalPage"
        case .illegalRibbonPage: "illegalRibbonPage"
        case .receiveDataTimeout: "receiveDataTimeout"
        case .nonDedicatedRibbon: "nonDedicatedRibbon"
        }
    }

    /// Whether retrying the same job could plausibly succeed once the user acts.
    ///
    /// Everything here is fixable at the printer — close the lid, load paper,
    /// let it cool. The cases excluded are ones where the job itself is wrong
    /// or the firmware refused the feature, and where a retry would only
    /// produce the same failure.
    public var isUserRecoverable: Bool {
        switch self {
        case .coverOpen, .outOfPaper, .lowBattery, .overheat, .paperOutException,
             .printerBusy, .temperatureLow, .printHeadLoose, .noRibbon, .wrongRibbon,
             .usedRibbon, .wrongPaper, .checkPaper, .abnormalPaperOutput,
             .batteryException, .noPrintHead, .disconnected, .communicationException,
             .receiveDataTimeout, .nonDedicatedRibbon:
            true
        default:
            false
        }
    }
}

/// Which of the printer's two sounds a settings packet refers to.
public enum SoundSettingItem: UInt8, CaseIterable, Sendable {
    case bluetoothConnection = 0x01
    case power = 0x02
}

/// Whether a sound packet reads or writes.
public enum SoundSettingAction: UInt8, Sendable {
    case set = 0x01
    case get = 0x02
}

/// Values for ``RequestCommand/printerConfig2``.
public enum PrinterConfig2Type: UInt8, Sendable {
    case time = 8
}

/// Read or write, for ``RequestCommand/printerConfig2``.
public enum PrinterConfig2Action: UInt8, Sendable {
    case set = 1
    case get = 2
}
