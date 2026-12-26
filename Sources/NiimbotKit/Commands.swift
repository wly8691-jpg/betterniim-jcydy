import Foundation

/// Command bytes BetterNiim sends to a printer.
///
/// The names describe observed behaviour rather than any vendor documentation,
/// which does not exist publicly. See `docs/PROTOCOL.md` for what is known,
/// what is guessed, and how each was established.
public enum RequestCommand: UInt8, CaseIterable, Sendable {
    /// Opens the session. Must be framed with a leading `0x03`.
    case connect = 0xC1
    case cancelPrint = 0xDA
    case calibrateHeight = 0x59
    case heartbeat = 0xDC
    case labelPositioningCalibration = 0x8E
    case pageEnd = 0xE3
    case printerLog = 0x05
    case pageStart = 0x03
    /// One row of bitmap, run-length collapsed across identical rows.
    case printBitmapRow = 0x85
    /// A row given as pixel indices. Only valid when the row has six or fewer black pixels.
    case printBitmapRowIndexed = 0x83
    case printClear = 0x20
    /// A run of blank rows.
    case printEmptyRow = 0x84
    case printEnd = 0xF3
    case printerInfo = 0x40
    case printerConfig = 0xAF
    case printerStatusData = 0xA5
    case printerReset = 0x28
    case printQuantity = 0x15
    case printStart = 0x01
    case printStatus = 0xA3
    /// Label-roll NFC tag.
    case rfidInfo = 0x1A
    /// Ribbon NFC tag, on models that take a ribbon.
    case rfidInfo2 = 0x1C
    case rfidSuccessTimes = 0x54
    case setAutoShutdownTime = 0x27
    case setDensity = 0x21
    case setPrintSpeed = 0x22
    case setLabelType = 0x23
    case setLanguageType = 0x26
    case setVolumeLevel = 0x2E
    case setAntiSetter = 0x2F
    /// Page geometry. The payload width varies by model family; see ``PacketBuilder``.
    case setPageSize = 0x13
    case setReversePrinterFeedOrMarginTop = 0x1E
    case soundSettings = 0x58
    case antiFake = 0x0B
    case getVolumeLevel = 0x70
    case printTestPage = 0x5A
    case startFirmwareUpgrade = 0xF5
    case firmwareCRC = 0x91
    case firmwareCommit = 0x92
    case firmwareChunk = 0x9B
    case firmwareNoMoreChunks = 0x9C
    /// Mid-page synchronisation point, sent every 200 rows by the models that need it.
    case printerCheckLine = 0x86
    case setCurrentTimeFormat = 0x11
    case getCurrentTimeFormatOrTemplateInfo = 0x12
    case printerConfig2 = 0x07
    case getKeyFunction = 0x09
    case getPrintQuality = 0x0D
    case getPrinterConfigurationWiFi = 0xA2
    case tubeTypeAndWidth = 0x0F
    case halfCut = 0x5C
    case getPrinterUsage = 0x19
    case getTemplateHistory = 0x17
    case getCompress = 0x89
    case getPrinterFree = 0xC3
}

/// Command bytes a printer sends back.
public enum ResponseCommand: UInt8, CaseIterable, Sendable {
    /// The printer understood the frame but does not implement the command.
    case notSupported = 0x00
    case connect = 0xC2
    case calibrateHeight = 0x69
    case cancelPrint = 0xD0
    case antiFake = 0x0C
    case heartbeatAdvanced1 = 0xDD
    case heartbeatBasic = 0xDE
    case heartbeatUnknown = 0xDF
    case heartbeatAdvanced2 = 0xD9
    case labelPositioningCalibration = 0x8F
    case pageStart = 0x04
    case printClear = 0x30
    case printerCheckLine = 0xD3
    case printEnd = 0xF4
    case printerConfig = 0xBF
    case printerLog = 0x06
    case printerInfoAutoShutdownTime = 0x47
    case printerInfoBluetoothAddress = 0x4D
    case printerInfoSpeed = 0x42
    case printerInfoDensity = 0x41
    case printerInfoLanguage = 0x46
    case printerInfoChargeLevel = 0x4A
    case printerInfoHardwareVersion = 0x4C
    case printerInfoLabelType = 0x43
    case printerInfoPrinterCode = 0x48
    case printerInfoSerialNumber = 0x4B
    case printerInfoSoftwareVersion = 0x49
    case printerInfoPrintMode = 0x4E
    case printerInfoArea = 0x4F
    case printerStatusData = 0xB5
    case printerReset = 0x38
    case printStatus = 0xB3
    /// Carries a ``PrinterErrorCode`` in its single data byte.
    case printError = 0xDB
    case printQuantity = 0x16
    case printStart = 0x02
    case rfidInfo = 0x1B
    case rfidInfo2 = 0x1D
    case rfidSuccessTimes = 0x64
    case setAutoShutdownTime = 0x37
    case setDensity = 0x31
    case setPrintSpeed = 0x32
    case setLabelType = 0x33
    case setLanguageType = 0x36
    case setVolumeLevel = 0x3E
    case setAntiSetter = 0x3F
    case setPageSize = 0x14
    case printMarginTop = 0x1F
    case setReversePrinterFeed = 0x1E
    case soundSettings = 0x68
    case pageEnd = 0xE4
    /// Emitted per page by the older D11 family, which has no status poll.
    case printerPageIndex = 0xE0
    case printTestPage = 0x6A
    case getVolumeLevel = 0x71
    case startFirmwareUpgrade = 0xF6
    case requestFirmwareCRC = 0x90
    case requestFirmwareChunk = 0x9A
    case firmwareCheckResult = 0x9D
    case firmwareResult = 0x9E
    case resetTimeout = 0xC6
    case setCurrentTimeFormat = 0x11
    case getCurrentTimeFormatOrTemplateInfo = 0x12
    case printerConfig2 = 0x08
    case getKeyFunction = 0x0A
    case getPrintQuality = 0x0D
    case getPrinterConfigurationWiFi = 0xB2
    case tubeTypeAndWidth = 0x0F
    case halfCut = 0x6C
    case getPrinterUsage = 0x19
    case getTemplateHistory = 0x17
    case getCompress = 0x88
    case getPrinterFree = 0xC4
}

extension RequestCommand {
    /// Responses that count as an answer to this request.
    ///
    /// `nil` marks a command the printer never answers; sending one and waiting
    /// would stall the print pipeline until the timeout fires.
    public var validResponses: [ResponseCommand]? {
        switch self {
        case .printBitmapRow, .printBitmapRowIndexed, .printEmptyRow:
            nil
        case .firmwareCRC, .firmwareChunk, .firmwareNoMoreChunks, .firmwareCommit:
            nil
        case .connect: [.connect]
        case .cancelPrint: [.cancelPrint]
        case .calibrateHeight: [.calibrateHeight]
        case .heartbeat:
            [.heartbeatBasic, .heartbeatUnknown, .heartbeatAdvanced1, .heartbeatAdvanced2]
        case .labelPositioningCalibration: [.labelPositioningCalibration]
        case .pageEnd: [.pageEnd]
        case .printerLog: [.printerLog]
        case .pageStart: [.pageStart]
        case .printClear: [.printClear]
        case .printEnd: [.printEnd]
        case .printerInfo:
            [
                .printerInfoArea, .printerInfoAutoShutdownTime, .printerInfoBluetoothAddress,
                .printerInfoChargeLevel, .printerInfoDensity, .printerInfoHardwareVersion,
                .printerInfoLabelType, .printerInfoLanguage, .printerInfoPrinterCode,
                .printerInfoSerialNumber, .printerInfoSoftwareVersion, .printerInfoSpeed,
                .printerInfoPrintMode,
            ]
        case .printerConfig: [.printerConfig]
        case .printerStatusData: [.printerStatusData]
        case .printerReset: [.printerReset]
        case .printQuantity: [.printQuantity]
        case .printStart: [.printStart]
        case .printStatus: [.printStatus]
        case .rfidInfo: [.rfidInfo]
        case .rfidInfo2: [.rfidInfo2]
        case .rfidSuccessTimes: [.rfidSuccessTimes]
        case .setAutoShutdownTime: [.setAutoShutdownTime]
        case .setDensity: [.setDensity]
        case .setPrintSpeed: [.setPrintSpeed]
        case .setLabelType: [.setLabelType]
        case .setLanguageType: [.setLanguageType]
        case .setVolumeLevel: [.setVolumeLevel]
        case .setAntiSetter: [.setAntiSetter]
        case .setPageSize: [.setPageSize]
        case .setReversePrinterFeedOrMarginTop: [.setReversePrinterFeed, .printMarginTop]
        case .soundSettings: [.soundSettings]
        case .antiFake: [.antiFake]
        case .getVolumeLevel: [.getVolumeLevel]
        case .printTestPage: [.printTestPage]
        case .startFirmwareUpgrade: [.startFirmwareUpgrade]
        case .printerCheckLine: [.printerCheckLine]
        case .setCurrentTimeFormat: [.setCurrentTimeFormat]
        case .getCurrentTimeFormatOrTemplateInfo: [.getCurrentTimeFormatOrTemplateInfo]
        case .printerConfig2: [.printerConfig2]
        case .getKeyFunction: [.getKeyFunction]
        case .getPrintQuality: [.getPrintQuality]
        case .getPrinterConfigurationWiFi: [.getPrinterConfigurationWiFi]
        case .tubeTypeAndWidth: [.tubeTypeAndWidth]
        case .halfCut: [.halfCut]
        case .getPrinterUsage: [.getPrinterUsage]
        case .getTemplateHistory: [.getTemplateHistory]
        case .getCompress: [.getCompress]
        case .getPrinterFree: [.getPrinterFree]
        }
    }

    /// Whether the printer stays silent after this command.
    public var isOneWay: Bool { validResponses == nil }
}

extension ResponseCommand {
    /// Command bytes that belong to the firmware-upload exchange and therefore
    /// arrive in the CRC-32 frame rather than the ordinary one.
    public static let firmwareFrameCommands: Set<UInt8> = [
        ResponseCommand.requestFirmwareCRC.rawValue,
        ResponseCommand.requestFirmwareChunk.rawValue,
        ResponseCommand.firmwareCheckResult.rawValue,
        ResponseCommand.firmwareResult.rawValue,
        RequestCommand.firmwareChunk.rawValue,
        RequestCommand.firmwareCRC.rawValue,
        RequestCommand.firmwareNoMoreChunks.rawValue,
        RequestCommand.firmwareCommit.rawValue,
    ]

    /// Whether this response reports a failure rather than a result.
    public var isError: Bool { self == .printError || self == .notSupported }
}
