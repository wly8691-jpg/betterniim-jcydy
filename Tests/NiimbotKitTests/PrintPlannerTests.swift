import Foundation
import Testing

@testable import NiimbotKit

@Suite("Packet construction")
struct PacketBuilderTests {
    @Test("Settings commands carry their value as a single byte")
    func settings() {
        #expect(PacketBuilder.setDensity(3).data == [0x03])
        #expect(PacketBuilder.setLabelType(.continuous).data == [0x03])
        #expect(PacketBuilder.setLabelType(.withGaps).data == [0x01])
        #expect(PacketBuilder.setAutoShutdownTime(.slot2).data == [0x02])
        #expect(PacketBuilder.heartbeat(.advanced2).data == [0x04])
        #expect(PacketBuilder.printerInfo(.serialNumber).data == [0x0B])
    }

    @Test("A density beyond a byte is clamped rather than wrapping")
    func clampsDensity() {
        #expect(PacketBuilder.setDensity(999).data == [0xFF])
        #expect(PacketBuilder.setDensity(-5).data == [0x00])
    }

    @Test("Page size has a distinct payload width per family")
    func pageSizeWidths() {
        #expect(PacketBuilder.setPageSize(rows: 240).data.count == 2)
        #expect(PacketBuilder.setPageSize(rows: 240, columns: 384).data.count == 4)
        #expect(PacketBuilder.setPageSize(rows: 240, columns: 384, copies: 2).data.count == 6)
        #expect(
            PacketBuilder.setPageSize(
                rows: 240, columns: 384, copies: 2, cutHeight: 0, cutType: 0
            ).data.count == 9
        )
        #expect(
            PacketBuilder.setPageSizeExtended(rows: 240, columns: 384, copies: 2).data.count == 13
        )
    }

    @Test("Page size is big-endian")
    func pageSizeEncoding() {
        let packet = PacketBuilder.setPageSize(rows: 240, columns: 384, copies: 2)
        #expect(packet.data == [0x00, 0xF0, 0x01, 0x80, 0x00, 0x02])
    }

    @Test("Print start has three payload widths, one per family")
    func printStartWidths() {
        #expect(PacketBuilder.printStart().data == [0x01])
        #expect(PacketBuilder.printStart(totalPages: 3).data == [0x00, 0x03])
        #expect(
            PacketBuilder.printStart(totalPages: 3, pageColor: 0).data
                == [0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00]
        )
        #expect(
            PacketBuilder.printStart(totalPages: 3, pageColor: 1, speed: 1).data
                == [0x00, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01, 0x01, 0x00]
        )
    }

    @Test("Bitmap row packets carry position, ink counts, repeat, then pixels")
    func bitmapRow() {
        let packed: [UInt8] = [0x80, 0x00, 0x00, 0x01]
        let packet = PacketBuilder.bitmapRow(
            at: 5, repeatCount: 2, packed: packed, printheadPixels: 384
        )
        #expect(packet.data.count == 6 + packed.count)
        #expect(Array(packet.data.prefix(2)) == [0x00, 0x05])
        #expect(packet.data[5] == 2)
        #expect(Array(packet.data.suffix(4)) == packed)
        #expect(packet.isOneWay, "bitmap rows are never acknowledged")
    }

    @Test("A sparse row is offered as indices, and a dense one is refused")
    func indexedRow() {
        let sparse: [UInt8] = [0x80, 0x00, 0x00, 0x01] // two ink pixels
        let indexed = PacketBuilder.indexedBitmapRow(
            at: 0, repeatCount: 1, packed: sparse, printheadPixels: 384
        )
        #expect(indexed != nil)
        // Two indices, two bytes each, after the six-byte header.
        #expect(indexed?.data.count == 10)

        // The firmware powers off above six ink pixels, so this must refuse.
        let dense = [UInt8](repeating: 0xFF, count: 4)
        #expect(
            PacketBuilder.indexedBitmapRow(
                at: 0, repeatCount: 1, packed: dense, printheadPixels: 384
            ) == nil
        )

        // A blank row has nothing to index.
        #expect(
            PacketBuilder.indexedBitmapRow(
                at: 0, repeatCount: 1, packed: [0x00], printheadPixels: 384
            ) == nil
        )
    }

    @Test("Blank runs carry position and a one-byte repeat")
    func emptyRows() {
        let packet = PacketBuilder.emptyRows(at: 300, repeatCount: 255)
        #expect(packet.data == [0x01, 0x2C, 0xFF])
    }

    @Test("Image packets pick the compact encoding only where it is allowed")
    func imagePacketSelection() {
        var bitmap = MonochromeBitmap(width: 64, height: 3)
        bitmap[0, 0] = true // sparse row
        for x in 0 ..< 64 { bitmap[x, 1] = true } // dense row
        // Row 2 is left blank.

        let encoded = ImageEncoder.encode(bitmap)
        let packets = PacketBuilder.imageDataPackets(for: encoded, printheadPixels: 384)

        #expect(packets.count == 3)
        #expect(packets[0].requestCommand == .printBitmapRowIndexed)
        #expect(packets[1].requestCommand == .printBitmapRow)
        #expect(packets[2].requestCommand == .printEmptyRow)
    }

    @Test("The compact encoding can be turned off entirely")
    func indexedRowsCanBeDisabled() {
        var bitmap = MonochromeBitmap(width: 64, height: 1)
        bitmap[0, 0] = true
        let encoded = ImageEncoder.encode(bitmap)
        let packets = PacketBuilder.imageDataPackets(
            for: encoded, printheadPixels: 384, allowIndexedRows: false
        )
        #expect(packets[0].requestCommand == .printBitmapRow)
    }

    @Test("Check lines are emitted only for the families that need them")
    func checkLines() {
        let encoded = ImageEncoder.encode(MonochromeBitmap(width: 64, height: 250))

        let without = PacketBuilder.imageDataPackets(for: encoded, printheadPixels: 384)
        #expect(!without.contains { $0.requestCommand == .printerCheckLine })

        let with = PacketBuilder.imageDataPackets(
            for: encoded, printheadPixels: 384, emitCheckLines: true
        )
        #expect(with.contains { $0.requestCommand == .printerCheckLine })
    }

    @Test("Tube width is sent in hundredths of a millimetre")
    func tubeWidth() {
        let packet = PacketBuilder.setTubeTypeAndWidth(type: 2, widthMM: 6.5)
        // 650 == 0x028A
        #expect(packet.data == [0x01, 0x01, 0x02, 0x02, 0x8A])
    }

    @Test("The printer clock is sent as year, month, day, hour, minute, second")
    func printerTime() {
        var components = DateComponents()
        components.year = 2026
        components.month = 8
        components.day = 28
        components.hour = 14
        components.minute = 30
        components.second = 5

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: components)!

        let packet = PacketBuilder.setPrinterTime(date, calendar: calendar)
        // 2026 == 0x07EA
        #expect(packet.data == [0x08, 0x01, 0x07, 0xEA, 8, 28, 14, 30, 5])
    }

    @Test("One-way commands are marked so nothing waits for a reply")
    func oneWayCommands() {
        for command in RequestCommand.allCases {
            let packet = PacketBuilder.make(command)
            #expect(packet.isOneWay == command.isOneWay)
            if !command.isOneWay {
                #expect(!packet.validResponses.isEmpty, "\(command) has no expected response")
            }
        }
    }

    @Test("Every response a command can produce is a distinct command byte")
    func responseSetsAreCoherent() {
        for command in RequestCommand.allCases {
            guard let responses = command.validResponses else { continue }
            #expect(Set(responses).count == responses.count, "\(command) lists a response twice")
        }
    }
}

@Suite("Print planning")
struct PrintPlannerTests {
    let registry = PrinterModelRegistry.shared

    private func page(width: Int = 384, height: Int = 32) -> PrintPage {
        var bitmap = MonochromeBitmap(width: width, height: height)
        for x in 0 ..< width { bitmap[x, 0] = true }
        return PrintPage(image: ImageEncoder.encode(bitmap))
    }

    private func commands(_ plan: PrintPlan) -> [RequestCommand] {
        plan.packets.compactMap(\.requestCommand)
    }

    @Test("The B1 family declares its pages up front and polls for completion")
    func b1Flow() throws {
        let model = try #require(registry.model(named: "B1"))
        let plan = try PrintPlanner.plan(pages: [page()], model: model, protocolVersion: 3)

        #expect(plan.family == .b1)
        #expect(plan.sendsPrintEnd)

        let structural = commands(plan).filter { $0 != .printBitmapRow && $0 != .printEmptyRow }
        #expect(
            structural == [
                .setDensity, .setLabelType, .printStart,
                .pageStart, .setPageSize, .pageEnd, .printEnd,
            ]
        )
        // Six-byte page size is the B1's dialect; four bytes prints a blank.
        let pageSize = try #require(plan.packets.first { $0.requestCommand == .setPageSize })
        #expect(pageSize.data.count == 6)
    }

    @Test("The D110 family clears, sets a quantity, and waits per page")
    func d110Flow() throws {
        let model = try #require(registry.model(named: "D110"))
        let plan = try PrintPlanner.plan(pages: [page(width: 96)], model: model)

        #expect(plan.family == .d110)
        let structural = commands(plan).filter { $0 != .printBitmapRow && $0 != .printEmptyRow }
        #expect(
            structural == [
                .setDensity, .setLabelType, .printStart,
                .printClear, .pageStart, .setPageSize, .printQuantity, .pageEnd, .printEnd,
            ]
        )
        #expect(plan.steps.contains { if case .awaitCompletion = $0 { true } else { false } })
    }

    @Test("The original D11 sends only a height and finishes on page index")
    func d11Flow() throws {
        let model = try #require(registry.model(named: "D11"))
        let plan = try PrintPlanner.plan(pages: [page(width: 96)], model: model)

        #expect(plan.family == .d11V1)
        let pageSize = try #require(plan.packets.first { $0.requestCommand == .setPageSize })
        #expect(pageSize.data.count == 2)

        let waits = plan.steps.compactMap { step -> CompletionStrategy? in
            if case let .awaitCompletion(strategy) = step { return strategy }
            return nil
        }
        #expect(waits.count == 1)
        if case let .pageIndex(pages, _) = waits[0] {
            #expect(pages == 1)
        } else {
            Issue.record("expected page-index completion, got \(waits[0])")
        }
    }

    @Test("The first-generation B21 re-sends the whole page for each copy")
    func b21Flow() throws {
        let model = try #require(registry.model(named: "B21"))
        let plan = try PrintPlanner.plan(
            pages: [PrintPage(image: page().image, copies: 3)], model: model
        )

        #expect(plan.family == .b21V1)
        #expect(commands(plan).filter { $0 == .pageStart }.count == 3)
        #expect(
            !plan.sendsPrintEnd,
            "this family signals completion by accepting printEnd, so the plan must not send another"
        )
        #expect(!commands(plan).contains(.printEnd))
    }

    @Test("The B21 L2B retries page start and acknowledges each page")
    func b21L2BFlow() throws {
        let model = try #require(registry.model(named: "B21_L2B"))
        let plan = try PrintPlanner.plan(pages: [page()], model: model)

        #expect(plan.family == .b21L2B)
        #expect(
            plan.steps.contains {
                if case .sendUntilAcknowledged = $0 { return true }
                return false
            }
        )
    }

    @Test("Protocol 4 models absorb the packet the firmware drops after printStart")
    func protocol4Flow() throws {
        let model = try #require(registry.model(named: "B1_PRO"))
        let plan = try PrintPlanner.plan(
            pages: [page(width: 560)], model: model, protocolVersion: 4
        )

        #expect(plan.family == .d110mV4)
        // A deliberately discarded status request, then a 13-byte page size.
        let list = commands(plan)
        let startIndex = try #require(list.firstIndex(of: .printStart))
        #expect(list[startIndex + 1] == .printStatus)

        let pageSize = try #require(plan.packets.first { $0.requestCommand == .setPageSize })
        #expect(pageSize.data.count == 13)

        // And a discarded heartbeat after printEnd, for the same reason.
        #expect(list.last == .heartbeat)
    }

    @Test("The H1S sends a nine-byte page size carrying cut geometry")
    func h1sFlow() throws {
        let model = try #require(registry.model(named: "H1S"))
        let plan = try PrintPlanner.plan(pages: [page(width: 96)], model: model)
        #expect(plan.family == .h1s)
        let pageSize = try #require(plan.packets.first { $0.requestCommand == .setPageSize })
        #expect(pageSize.data.count == 9)
    }

    @Test("Every family produces a plan that starts and finishes a job")
    func everyFamilyIsCoherent() throws {
        for family in PrintTaskFamily.allCases {
            let model = try #require(
                registry.models.first { $0.printTaskFamily == family },
                "no model selects \(family)"
            )
            let plan = try PrintPlanner.plan(
                pages: [page(width: model.printheadPixels)], model: model
            )
            let list = commands(plan)

            #expect(list.contains(.setDensity), "\(family) never sets density")
            #expect(list.contains(.setLabelType), "\(family) never sets label type")
            #expect(list.contains(.printStart), "\(family) never starts a job")
            #expect(list.contains(.pageEnd), "\(family) never ends a page")
            #expect(
                list.contains(.printBitmapRow) || list.contains(.printBitmapRowIndexed),
                "\(family) sends no pixels"
            )
        }
    }

    @Test("Copies are counted the same way whichever family expresses them")
    func copiesAreDeclared() throws {
        for family in PrintTaskFamily.allCases {
            let model = try #require(registry.models.first { $0.printTaskFamily == family })
            let plan = try PrintPlanner.plan(
                pages: [PrintPage(image: page(width: model.printheadPixels).image, copies: 4)],
                model: model
            )
            #expect(plan.declaredPageCount == 4, "\(family) miscounted its pages")
        }
    }

    @Test("Several distinct designs print as one job rather than several")
    func multiplePages() throws {
        let model = try #require(registry.model(named: "B1"))
        let pages = [
            PrintPage(image: page().image, copies: 2),
            PrintPage(image: page(height: 64).image, copies: 1),
        ]
        let plan = try PrintPlanner.plan(pages: pages, model: model)

        #expect(plan.declaredPageCount == 3)
        #expect(commands(plan).filter { $0 == .pageStart }.count == 2)
        #expect(commands(plan).filter { $0 == .printStart }.count == 1)
    }

    @Test("A design wider than the print head is refused before anything is sent")
    func rejectsOverwideDesign() throws {
        let model = try #require(registry.model(named: "D11")) // 96 dots
        #expect(throws: ProtocolError.self) {
            try PrintPlanner.plan(pages: [page(width: 384)], model: model)
        }
    }

    @Test("Density is clamped to the model's range by the planner")
    func clampsDensity() throws {
        let model = try #require(registry.model(named: "D11")) // maximum 3
        let plan = try PrintPlanner.plan(
            pages: [page(width: 96)],
            model: model,
            options: PrintOptions(density: 5)
        )
        let density = try #require(plan.packets.first { $0.requestCommand == .setDensity })
        #expect(density.data == [0x03])
    }

    @Test("Tube parameters are sent only by the family that understands them")
    func tubeParameters() throws {
        let model = try #require(registry.model(named: "B1_PRO"))
        var options = PrintOptions(labelType: .continuous)
        options.tubeType = 1
        options.tubeWidthMM = 6

        let plan = try PrintPlanner.plan(
            pages: [page(width: 560)], model: model, protocolVersion: 4, options: options
        )
        #expect(commands(plan).contains(.tubeTypeAndWidth))

        let b1 = try #require(registry.model(named: "B1"))
        let plainPlan = try PrintPlanner.plan(pages: [page()], model: b1, options: options)
        #expect(!commands(plainPlan).contains(.tubeTypeAndWidth))
    }

    @Test("A plan's packets are exactly its sending steps, in order")
    func packetsMatchSteps() throws {
        let model = try #require(registry.model(named: "B1"))
        let plan = try PrintPlanner.plan(pages: [page()], model: model)

        let sendingSteps = plan.steps.filter {
            if case .awaitCompletion = $0 { return false }
            return true
        }
        #expect(plan.packets.count == sendingSteps.count)
    }
}
