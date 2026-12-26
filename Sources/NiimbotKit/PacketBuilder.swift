import Foundation

/// Constructs every packet BetterNiim sends.
///
/// Each method returns a value; nothing here touches a transport. That is what
/// lets the whole command vocabulary be checked against recorded byte streams
/// in unit tests, with no printer and no simulator involved.
public enum PacketBuilder {
    /// Build a packet with the response set implied by its command.
    public static func make(_ command: RequestCommand, data: [UInt8] = [0x01]) -> NiimbotPacket {
        NiimbotPacket(
            request: command,
            data: data,
            validResponses: command.validResponses ?? [],
            isOneWay: command.isOneWay
        )
    }

    // MARK: - Session

    public static func connect() -> NiimbotPacket { make(.connect) }

    public static func printerStatusData() -> NiimbotPacket { make(.printerStatusData) }

    public static func printerInfo(_ type: PrinterInfoType) -> NiimbotPacket {
        make(.printerInfo, data: [type.rawValue])
    }

    public static func heartbeat(_ type: HeartbeatType) -> NiimbotPacket {
        make(.heartbeat, data: [type.rawValue])
    }

    public static func rfidInfo() -> NiimbotPacket { make(.rfidInfo) }

    public static func ribbonRFIDInfo() -> NiimbotPacket { make(.rfidInfo2) }

    public static func printerReset() -> NiimbotPacket { make(.printerReset) }

    // MARK: - Settings

    public static func setDensity(_ value: Int) -> NiimbotPacket {
        make(.setDensity, data: [UInt8(clamping: value)])
    }

    public static func setLabelType(_ type: LabelType) -> NiimbotPacket {
        make(.setLabelType, data: [type.rawValue])
    }

    public static func setAutoShutdownTime(_ time: AutoShutdownTime) -> NiimbotPacket {
        make(.setAutoShutdownTime, data: [time.rawValue])
    }

    public static func setSoundEnabled(_ item: SoundSettingItem, _ enabled: Bool) -> NiimbotPacket {
        make(.soundSettings, data: [SoundSettingAction.set.rawValue, item.rawValue, enabled ? 1 : 0])
    }

    public static func getSoundEnabled(_ item: SoundSettingItem) -> NiimbotPacket {
        make(.soundSettings, data: [SoundSettingAction.get.rawValue, item.rawValue, 0x01])
    }

    /// Set the printer's clock, for models that stamp labels with a date.
    public static func setPrinterTime(_ date: Date, calendar: Calendar = .current) -> NiimbotPacket {
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date
        )
        var data: [UInt8] = [PrinterConfig2Type.time.rawValue, PrinterConfig2Action.set.rawValue]
        data.append(contentsOf: UInt16(clamping: parts.year ?? 0).bigEndianBytes)
        data.append(UInt8(clamping: parts.month ?? 1))
        data.append(UInt8(clamping: parts.day ?? 1))
        data.append(UInt8(clamping: parts.hour ?? 0))
        data.append(UInt8(clamping: parts.minute ?? 0))
        data.append(UInt8(clamping: parts.second ?? 0))
        return make(.printerConfig2, data: data)
    }

    /// Feed and re-measure the label gap.
    ///
    /// On a B1 this ejects roughly 15 cm of stock, so the UI warns before it.
    public static func labelPositioningCalibration(_ value: Int) -> NiimbotPacket {
        make(.labelPositioningCalibration, data: [UInt8(clamping: value)])
    }

    public static func printTestPage() -> NiimbotPacket { make(.printTestPage) }

    public static func cancelPrint() -> NiimbotPacket { make(.cancelPrint) }

    // MARK: - Job structure

    public static func printStart() -> NiimbotPacket { make(.printStart) }

    public static func printStart(totalPages: Int) -> NiimbotPacket {
        make(.printStart, data: UInt16(clamping: totalPages).bigEndianBytes)
    }

    /// The seven-byte start used by the B1 family.
    ///
    /// With `totalPages > 1` the paper parks at the head between pages and only
    /// feeds clear after the last one, which is what makes a multi-copy run come
    /// out as a strip rather than as separate, wasteful advances.
    public static func printStart(totalPages: Int, pageColor: Int) -> NiimbotPacket {
        var data = UInt16(clamping: totalPages).bigEndianBytes
        data.append(contentsOf: [0x00, 0x00, 0x00, 0x00])
        data.append(UInt8(clamping: pageColor))
        return make(.printStart, data: data)
    }

    /// The nine-byte start used by protocol 4 models, which also carries speed.
    public static func printStart(
        totalPages: Int,
        pageColor: Int,
        speed: Int,
        flag: Bool = false
    ) -> NiimbotPacket {
        var data = UInt16(clamping: totalPages).bigEndianBytes
        data.append(contentsOf: [0x00, 0x00, 0x00, 0x00])
        data.append(UInt8(clamping: pageColor))
        data.append(UInt8(clamping: speed))
        data.append(flag ? 0x01 : 0x00)
        return make(.printStart, data: data)
    }

    public static func printEnd() -> NiimbotPacket { make(.printEnd) }
    public static func pageStart() -> NiimbotPacket { make(.pageStart) }
    public static func pageEnd() -> NiimbotPacket { make(.pageEnd) }
    public static func printClear() -> NiimbotPacket { make(.printClear) }
    public static func printStatus() -> NiimbotPacket { make(.printStatus) }

    public static func printQuantity(_ quantity: Int) -> NiimbotPacket {
        make(.printQuantity, data: UInt16(clamping: quantity).bigEndianBytes)
    }

    // MARK: - Page geometry
    //
    // The same command takes payloads of five different widths. Which one a
    // printer accepts is a property of its family, not of its firmware version
    // alone, and sending the wrong width is the difference between a page and a
    // blank feed. `PrintPlanner` picks; these just build.

    /// Two-byte form: height only. Original D11.
    public static func setPageSize(rows: Int) -> NiimbotPacket {
        make(.setPageSize, data: UInt16(clamping: rows).bigEndianBytes)
    }

    /// Four-byte form: height and width. D110 family.
    public static func setPageSize(rows: Int, columns: Int) -> NiimbotPacket {
        var data = UInt16(clamping: rows).bigEndianBytes
        data.append(contentsOf: UInt16(clamping: columns).bigEndianBytes)
        return make(.setPageSize, data: data)
    }

    /// Six-byte form: height, width and copies. B1 family.
    public static func setPageSize(rows: Int, columns: Int, copies: Int) -> NiimbotPacket {
        var data = UInt16(clamping: rows).bigEndianBytes
        data.append(contentsOf: UInt16(clamping: columns).bigEndianBytes)
        data.append(contentsOf: UInt16(clamping: copies).bigEndianBytes)
        return make(.setPageSize, data: data)
    }

    /// Nine-byte form, adding cut geometry. H1S.
    public static func setPageSize(
        rows: Int,
        columns: Int,
        copies: Int,
        cutHeight: Int,
        cutType: Int
    ) -> NiimbotPacket {
        var data = UInt16(clamping: rows).bigEndianBytes
        data.append(contentsOf: UInt16(clamping: columns).bigEndianBytes)
        data.append(contentsOf: UInt16(clamping: copies).bigEndianBytes)
        data.append(contentsOf: UInt16(clamping: cutHeight).bigEndianBytes)
        data.append(UInt8(clamping: cutType))
        return make(.setPageSize, data: data)
    }

    /// Thirteen-byte form used by protocol 4 models.
    ///
    /// The trailing 32 bytes are a template identifier the vendor app uses for
    /// its cloud designs. BetterNiim has no such concept and sends none, which
    /// the firmware accepts.
    public static func setPageSizeExtended(
        rows: Int,
        columns: Int,
        copies: Int,
        cutHeight: Int = 0,
        cutType: Int = 0,
        sendAll: Int = 0,
        partHeight: Int = 0,
        serial: [UInt8] = []
    ) -> NiimbotPacket {
        var data = UInt16(clamping: rows).bigEndianBytes
        data.append(contentsOf: UInt16(clamping: columns).bigEndianBytes)
        data.append(contentsOf: UInt16(clamping: copies).bigEndianBytes)
        data.append(contentsOf: UInt16(clamping: cutHeight).bigEndianBytes)
        data.append(UInt8(clamping: cutType))
        data.append(0x00)
        data.append(UInt8(clamping: sendAll))
        data.append(contentsOf: UInt16(clamping: partHeight).bigEndianBytes)
        data.append(contentsOf: serial)
        return make(.setPageSize, data: data)
    }

    // MARK: - Bitmap rows

    /// A run of blank lines.
    public static func emptyRows(at position: Int, repeatCount: Int) -> NiimbotPacket {
        make(
            .printEmptyRow,
            data: UInt16(clamping: position).bigEndianBytes + [UInt8(clamping: repeatCount)]
        )
    }

    /// A run of identical lines carrying pixels.
    public static func bitmapRow(
        at position: Int,
        repeatCount: Int,
        packed: [UInt8],
        printheadPixels: Int,
        countMode: InkCountMode = .auto
    ) -> NiimbotPacket {
        let counts = InkCounts.count(packed, printheadPixels: printheadPixels, mode: countMode)
        var data = UInt16(clamping: position).bigEndianBytes
        data.append(contentsOf: counts.partsArray)
        data.append(UInt8(clamping: repeatCount))
        data.append(contentsOf: packed)
        return make(.printBitmapRow, data: data)
    }

    /// A sparse line, given as the indices of its ink pixels.
    ///
    /// Cheaper on the wire than a full row, and for a mostly blank line that
    /// matters: a 384-dot row costs 48 bytes packed but 12 as indices. The
    /// firmware refuses more than six indices — it powers off rather than
    /// erroring — so this returns `nil` above that and the caller sends a full
    /// row instead.
    public static func indexedBitmapRow(
        at position: Int,
        repeatCount: Int,
        packed: [UInt8],
        printheadPixels: Int,
        countMode: InkCountMode = .auto
    ) -> NiimbotPacket? {
        let counts = InkCounts.count(packed, printheadPixels: printheadPixels, mode: countMode)
        guard counts.total <= maximumIndexedPixels, counts.total > 0 else { return nil }
        var data = UInt16(clamping: position).bigEndianBytes
        data.append(contentsOf: counts.partsArray)
        data.append(UInt8(clamping: repeatCount))
        data.append(contentsOf: ImageEncoder.pixelIndices(in: packed))
        return make(.printBitmapRowIndexed, data: data)
    }

    /// The firmware's hard limit on indices in one indexed row packet.
    public static let maximumIndexedPixels = 6

    /// Mid-page synchronisation marker.
    public static func checkLine(_ line: Int) -> NiimbotPacket {
        make(.printerCheckLine, data: UInt16(clamping: line).bigEndianBytes + [0x01])
    }

    /// Translate encoded rows into the packets that carry them.
    public static func imageDataPackets(
        for image: EncodedImage,
        printheadPixels: Int,
        countMode: InkCountMode = .auto,
        allowIndexedRows: Bool = true,
        emitCheckLines: Bool = false
    ) -> [NiimbotPacket] {
        var packets: [NiimbotPacket] = []
        packets.reserveCapacity(image.rows.count)

        for row in image.rows {
            switch row.kind {
            case .blank:
                packets.append(emptyRows(at: row.rowNumber, repeatCount: row.repeatCount))

            case let .pixels(packed):
                if allowIndexedRows, row.blackPixelCount <= maximumIndexedPixels,
                   let indexed = indexedBitmapRow(
                       at: row.rowNumber,
                       repeatCount: row.repeatCount,
                       packed: packed,
                       printheadPixels: printheadPixels,
                       countMode: countMode
                   )
                {
                    packets.append(indexed)
                } else {
                    packets.append(
                        bitmapRow(
                            at: row.rowNumber,
                            repeatCount: row.repeatCount,
                            packed: packed,
                            printheadPixels: printheadPixels,
                            countMode: countMode
                        )
                    )
                }

            case .checkpoint:
                if emitCheckLines {
                    packets.append(checkLine(row.rowNumber))
                }
            }
        }
        return packets
    }

    // MARK: - Consumable-specific

    /// Declare the heat-shrink tube loaded, for models that take one.
    public static func setTubeTypeAndWidth(type: Int, widthMM: Double) -> NiimbotPacket {
        let fixed = UInt16(clamping: Int((widthMM * 100).rounded(.down)))
        return make(
            .tubeTypeAndWidth,
            data: [0x01, 0x01, UInt8(clamping: type)] + fixed.bigEndianBytes
        )
    }

    /// Enable partial cutting, which scores the backing but leaves the strip joined.
    public static func setHalfCut(_ enabled: Bool) -> NiimbotPacket {
        make(.halfCut, data: [0x01, enabled ? 0x01 : 0x00])
    }
}
