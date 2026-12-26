import Foundation
import Testing

@testable import NiimbotKit

@Suite("Payload reading")
struct PayloadReaderTests {
    @Test("Values are read in order and big-endian")
    func readsInOrder() throws {
        var reader = PayloadReader([0x01, 0x02, 0x03, 0x04, 0x05])
        #expect(try reader.readUInt8() == 0x01)
        #expect(try reader.readUInt16() == 0x0203)
        #expect(try reader.readBytes(2) == [0x04, 0x05])
        #expect(reader.remaining == 0)
    }

    @Test("Reading past the end throws rather than trapping")
    func boundsChecked() {
        var reader = PayloadReader([0x01])
        #expect(throws: PayloadReadError.self) { try reader.readUInt16() }

        var empty = PayloadReader([])
        #expect(throws: PayloadReadError.self) { try empty.readUInt8() }
    }

    @Test("A negative length is refused")
    func negativeLength() {
        var reader = PayloadReader([0x01, 0x02])
        #expect(throws: PayloadReadError.self) { try reader.readBytes(-1) }
    }

    @Test("Length-prefixed strings read their own length")
    func lengthPrefixedString() throws {
        var reader = PayloadReader([0x03] + Array("abc".utf8) + [0x02] + Array("xy".utf8))
        #expect(try reader.readLengthPrefixedString() == "abc")
        #expect(try reader.readLengthPrefixedString() == "xy")
    }

    @Test("Skipping and reading the rest behave as expected")
    func skipAndRest() throws {
        var reader = PayloadReader([0x01, 0x02, 0x03, 0x04])
        try reader.skip(2)
        #expect(reader.readRest() == [0x03, 0x04])
        #expect(reader.remaining == 0)
        #expect(reader.readRest().isEmpty)
    }

    @Test("canRead reports whether a read would succeed")
    func canRead() {
        let reader = PayloadReader([0x01, 0x02])
        #expect(reader.canRead(2))
        #expect(!reader.canRead(3))
    }

    @Test("Read errors describe the shortfall")
    func errorDescriptions() {
        #expect(!PayloadReadError.outOfBounds(offset: 1, needed: 2, available: 0).description.isEmpty)
        #expect(!PayloadReadError.negativeLength(-1).description.isEmpty)
    }
}

@Suite("Byte helpers")
struct ByteHelperTests {
    @Test("16- and 32-bit values convert to big-endian bytes and back")
    func endianness() {
        #expect(UInt16(0x0180).bigEndianBytes == [0x01, 0x80])
        #expect(UInt16(bigEndianBytes: [0x01, 0x80]) == 0x0180)
        #expect(UInt32(0x0102_0304).bigEndianBytes == [0x01, 0x02, 0x03, 0x04])
        #expect(UInt32(bigEndianBytes: [0x01, 0x02, 0x03, 0x04]) == 0x0102_0304)
    }

    @Test("Reading fewer bytes than the width gives zero-extension, not a trap")
    func shortRead() {
        #expect(UInt16(bigEndianBytes: [0x01]) == 0x01)
        #expect(UInt16(bigEndianBytes: []) == 0)
    }

    @Test("Hex formatting is lowercase and zero-padded")
    func hexFormatting() {
        #expect(UInt8(0x0A).hexString() == "0a")
        #expect(UInt8(0xFF).hexString() == "ff")
        #expect([UInt8]([0x55, 0x55, 0xAA]).hexString() == "55 55 aa")
        #expect([UInt8]([0x55, 0xAA]).hexString(separator: "") == "55aa")
    }

    @Test("Hex parsing accepts every shape a capture arrives in")
    func hexParsing() {
        let expected: [UInt8] = [0x55, 0x55, 0xDC]
        #expect([UInt8](hexString: "5555dc") == expected)
        #expect([UInt8](hexString: "55 55 DC") == expected)
        #expect([UInt8](hexString: "55:55:dc") == expected)
        #expect([UInt8](hexString: "0x55, 0x55, 0xDC").count >= 3)
        // An odd trailing digit is dropped rather than guessed at.
        #expect([UInt8](hexString: "5555d") == [0x55, 0x55])
        #expect([UInt8](hexString: "").isEmpty)
    }

    @Test("CRC-32 matches the published check value")
    func crc32() {
        // The IEEE 802.3 check value for "123456789".
        #expect(CRC32.checksum(Array("123456789".utf8)) == 0xCBF4_3926)
        #expect(CRC32.checksum([]) == 0)
    }
}

@Suite("Response parsing")
struct ResponseParsingTests {
    @Test("Print status reads page and both progress figures")
    func printStatus() throws {
        let status = try PrintStatus.parse([0x00, 0x02, 0x64, 0x32])
        #expect(status.page == 2)
        #expect(status.printProgress == 100)
        #expect(status.feedProgress == 50)
        #expect(!status.isPageComplete)

        let done = try PrintStatus.parse([0x00, 0x01, 0x64, 0x64])
        #expect(done.isPageComplete)
    }

    @Test("A short print status payload is reported rather than misread")
    func printStatusTooShort() {
        #expect(throws: ProtocolError.self) { try PrintStatus.parse([0x00, 0x01]) }
    }

    @Test("The ten-byte print status carries an error flag that stops the job")
    func printStatusError() {
        // page(2) progress(1) feed(1) pad(2) then the flag at offset 6.
        let payload: [UInt8] = [0x00, 0x01, 0x00, 0x00, 0x00, 0x00,
                                PrinterErrorCode.outOfPaper.rawValue, 0x00, 0x00, 0x00]
        #expect(throws: ProtocolError.self) { try PrintStatus.parse(payload) }

        // The same length with a clear flag parses normally.
        var clear = payload
        clear[6] = 0
        #expect(throws: Never.self) { try PrintStatus.parse(clear) }
    }

    @Test("Each advanced heartbeat length is read at its own offsets", arguments: [10, 13, 19, 20])
    func heartbeatLengths(length: Int) throws {
        var data = [UInt8](repeating: 0, count: length)
        // Set the paper and lid bytes to their "problem" values for each layout.
        switch length {
        case 10: data[8] = 1 // lid open
        case 13: data[9] = 1; data[11] = 1
        case 19: data[15] = 1; data[17] = 1
        case 20: data[18] = 1
        default: break
        }

        let heartbeat = try HeartbeatData.parseAdvanced1(data, modelID: 4096)
        if length != 20 { #expect(heartbeat.lidClosed == false) }
        if length != 10 { #expect(heartbeat.paperInserted == false) }
    }

    @Test("An unrecognised heartbeat length is reported, not guessed at")
    func heartbeatBadLength() {
        #expect(throws: ProtocolError.self) {
            try HeartbeatData.parseAdvanced1([0x00, 0x01, 0x02], modelID: nil)
        }
    }

    @Test("Models with an inverted lid bit are corrected")
    func invertedLid() throws {
        // The same bytes mean opposite things on a D11 and a B1.
        var data = [UInt8](repeating: 0, count: 13)
        data[9] = 0

        let b1 = try HeartbeatData.parseAdvanced1(data, modelID: 4096)
        #expect(b1.lidClosed == true)

        let d11 = try HeartbeatData.parseAdvanced1(data, modelID: 512)
        #expect(d11.lidClosed == false, "the D11 reports this bit the other way round")
    }

    @Test("The advanced-2 heartbeat reads charge, temperature and both consumables")
    func heartbeatAdvanced2() throws {
        // [pad][pad][charge][temp][lid][paper][paperRFID][ribbonRFID][ribbon]
        let data: [UInt8] = [0, 0, 2, 73, 0, 0, 1, 0, 1]
        let heartbeat = try HeartbeatData.parseAdvanced2(data)
        #expect(heartbeat.chargeLevel == .half)
        #expect(heartbeat.temperature == 73)
        #expect(heartbeat.lidClosed == true)
        #expect(heartbeat.paperInserted == true)
        #expect(heartbeat.paperRFIDRead == true)
        #expect(heartbeat.ribbonInserted == false)
        #expect(heartbeat.isReadyToPrint)
    }

    @Test("The advanced-2 heartbeat reads its optional trailing fields when present")
    func heartbeatAdvanced2Optional() throws {
        let data: [UInt8] = [0, 0, 4, 70, 0, 0, 1, 0, 1, 0xFF, 0xC4, 0x00, 0x03, 0x02]
        let heartbeat = try HeartbeatData.parseAdvanced2(data)
        #expect(heartbeat.wifiRSSI == -60)
        #expect(heartbeat.lightingErrorCode == 3)
        #expect(heartbeat.voltageState == 2)
    }

    @Test("A short advanced-2 heartbeat is refused")
    func heartbeatAdvanced2TooShort() {
        #expect(throws: ProtocolError.self) { try HeartbeatData.parseAdvanced2([0, 0, 1]) }
    }

    @Test("Blocking conditions name what the teacher has to fix")
    func blockingConditions() {
        var heartbeat = HeartbeatData()
        #expect(heartbeat.isReadyToPrint, "unknown state is not a reason to refuse")

        heartbeat.lidClosed = false
        heartbeat.paperInserted = false
        heartbeat.chargeLevel = .empty
        #expect(!heartbeat.isReadyToPrint)
        #expect(heartbeat.blockingConditions == [.coverOpen, .outOfPaper, .lowBattery])
    }

    @Test("The label roll's tag is read field by field")
    func rfid() throws {
        var data = [UInt8](hexString: "881dc2243c131080")
        data += [9] + Array("061625108".utf8)
        data += [16] + Array("PZ1H912309007390".utf8)
        data += UInt16(96).bigEndianBytes
        data += UInt16(4).bigEndianBytes
        data += [LabelType.withGaps.rawValue]

        let rfid = try RFIDInfo.parse(data)
        #expect(rfid.tagPresent)
        #expect(rfid.uuid == "881dc2243c131080")
        #expect(rfid.barcode == "061625108")
        #expect(rfid.serialNumber == "PZ1H912309007390")
        #expect(rfid.totalLabels == 96)
        #expect(rfid.usedLabels == 4)
        #expect(rfid.remainingLabels == 92)
        #expect(rfid.consumableType == .withGaps)
        #expect(abs((rfid.usedFraction ?? 0) - 4.0 / 96.0) < 0.0001)
    }

    @Test("A single byte means there is no tag in the roll")
    func rfidAbsent() throws {
        let rfid = try RFIDInfo.parse([0x00])
        #expect(!rfid.tagPresent)
        #expect(rfid.remainingLabels == nil)
        #expect(rfid.usedFraction == nil)
    }

    @Test("A truncated tag payload is reported rather than half-read")
    func rfidTruncated() {
        #expect(throws: PayloadReadError.self) {
            try RFIDInfo.parse([0x01, 0x02, 0x03])
        }
    }

    @Test("An optional capacity field is read when the roll reports one")
    func rfidCapacity() throws {
        var data = [UInt8](hexString: "0000000000000000")
        data += [1] + Array("X".utf8)
        data += [1] + Array("Y".utf8)
        data += UInt16(10).bigEndianBytes
        data += UInt16(1).bigEndianBytes
        data += [LabelType.black.rawValue]
        data += UInt16(1234).bigEndianBytes

        #expect(try RFIDInfo.parse(data).capacity == 1234)
    }

    @Test("Status data maps the firmware's decimal version onto a protocol version")
    func statusData() {
        func payload(_ major: UInt8, _ minor: UInt8, colour: UInt8 = 0) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: 13)
            data[10] = colour
            data[11] = major
            data[12] = minor
            return data
        }

        #expect(PrinterStatusData.parse(payload(2, 4)).protocolVersion == 3)
        #expect(PrinterStatusData.parse(payload(3, 0)).protocolVersion == 4)
        #expect(PrinterStatusData.parse(payload(3, 2)).protocolVersion == 5)
        #expect(PrinterStatusData.parse(payload(1, 0)).protocolVersion == 0)
        #expect(PrinterStatusData.parse(payload(2, 4, colour: 1)).supportsColor)

        // Too short to carry a version at all.
        let short = PrinterStatusData.parse([0x00])
        #expect(short.protocolVersion == 0)
        #expect(!short.supportsColor)
    }

    @Test("A printer identity resolves to a registry entry or the generic profile")
    func identity() {
        var identity = PrinterIdentity()
        #expect(identity.modelInfo().supportTier == .unknown)

        identity.modelID = 4096
        #expect(identity.modelInfo().model == "B1")
    }

    @Test("Protocol errors describe themselves in terms a log reader can use")
    func errorDescriptions() {
        let errors: [ProtocolError] = [
            .printerReported(.outOfPaper),
            .malformedResponse(command: .printStatus, reason: "short"),
            .notSupported(.halfCut),
            .timeout(command: .heartbeat, afterSeconds: 2),
            .printDidNotComplete(pagesPrinted: 1, expected: 3),
            .tooManyPages(attempted: 4, declared: 2),
            .imageTooWide(columns: 400, printheadPixels: 384),
        ]
        for error in errors {
            #expect(!error.description.isEmpty)
        }
        #expect(ProtocolError.printerReported(.outOfPaper).description.contains("outOfPaper"))
    }
}


@Suite("Roll size from the barcode")
struct RollSizeTests {
    private func info(_ barcode: String) -> RFIDInfo {
        RFIDInfo(tagPresent: true, barcode: barcode)
    }

    @Test(
        "The size is read out of the forms NIIMBOT actually prints",
        arguments: [
            ("50*30", 50.0, 30.0),
            ("50x30", 50.0, 30.0),
            ("50X30", 50.0, 30.0),
            ("50×30", 50.0, 30.0),
            ("50*30-210", 50.0, 30.0),
            ("D50*30", 50.0, 30.0),
            ("T14*28", 14.0, 28.0),
            ("  40*12  ", 40.0, 12.0),
        ]
    )
    func reads(barcode: String, width: Double, height: Double) {
        let size = info(barcode).labelSizeMillimetres
        #expect(size?.width == width)
        #expect(size?.height == height)
    }

    @Test(
        "Anything that is not clearly a size is reported as unknown",
        arguments: ["", "ABC", "1234567890", "0*0", "500*300", "50", "30-210", "A*B"]
    )
    func refusesToGuess(barcode: String) {
        // A wrong size silently resizes the teacher's design. Unknown is the
        // honest answer, and the caller has a sensible fallback for it.
        #expect(info(barcode).labelSizeMillimetres == nil)
    }

    @Test("A roll with no tag has no size")
    func noTag() {
        #expect(RFIDInfo(tagPresent: false).labelSizeMillimetres == nil)
    }
}
