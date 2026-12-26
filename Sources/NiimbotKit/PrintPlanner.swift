import Foundation

/// Everything adjustable about a print run.
public struct PrintOptions: Hashable, Sendable {
    public var labelType: LabelType
    /// Heat setting. Clamped to the model's range by ``PrintPlanner``.
    public var density: Int
    /// `0` for quality, `1` for speed, on models that distinguish.
    public var speed: Int
    /// Ribbon colour index for multicolour stock.
    public var pageColor: Int
    /// Score the backing without severing, on models with a cutter.
    public var halfCut: Bool?
    public var tubeType: Int?
    public var tubeWidthMM: Double?
    /// Allow the compact indexed encoding for sparse rows.
    public var allowIndexedRows: Bool

    public var statusPollIntervalMilliseconds: Int
    public var statusTimeoutMilliseconds: Int
    public var pageTimeoutMilliseconds: Int

    public init(
        labelType: LabelType = .withGaps,
        density: Int = 3,
        speed: Int = 1,
        pageColor: Int = 0,
        halfCut: Bool? = nil,
        tubeType: Int? = nil,
        tubeWidthMM: Double? = nil,
        allowIndexedRows: Bool = true,
        statusPollIntervalMilliseconds: Int = 300,
        statusTimeoutMilliseconds: Int = 5000,
        pageTimeoutMilliseconds: Int = 10000
    ) {
        self.labelType = labelType
        self.density = density
        self.speed = speed
        self.pageColor = pageColor
        self.halfCut = halfCut
        self.tubeType = tubeType
        self.tubeWidthMM = tubeWidthMM
        self.allowIndexedRows = allowIndexedRows
        self.statusPollIntervalMilliseconds = statusPollIntervalMilliseconds
        self.statusTimeoutMilliseconds = statusTimeoutMilliseconds
        self.pageTimeoutMilliseconds = pageTimeoutMilliseconds
    }
}

/// One distinct design in a job, with how many copies of it to print.
///
/// A job holds several of these so that a class set of thirty different name
/// tags is one print run rather than thirty, which matters: each run costs a
/// label-gap calibration feed and several centimetres of stock.
public struct PrintPage: Hashable, Sendable {
    public let image: EncodedImage
    public let copies: Int

    public init(image: EncodedImage, copies: Int = 1) {
        self.image = image
        self.copies = max(1, copies)
    }
}

/// A single action in a print plan.
public enum PrintStep: Hashable, Sendable {
    /// Send and wait for one of the packet's valid responses.
    case send(NiimbotPacket)
    /// Send and continue immediately, whatever the printer does.
    case sendIgnoringResponse(NiimbotPacket)
    /// Send repeatedly until the printer answers with a success byte.
    case sendUntilAcknowledged(NiimbotPacket, attempts: Int, delayMilliseconds: Int)
    /// Block until the job or page reaches a completion condition.
    case awaitCompletion(CompletionStrategy)
}

/// How the end of a page or a job is detected.
///
/// Families differ here more than anywhere else: some answer a status poll,
/// some emit an unsolicited page index, and some only reveal that they have
/// finished by finally accepting a `printEnd`.
public enum CompletionStrategy: Hashable, Sendable {
    /// Poll ``RequestCommand/printStatus`` until the page count is reached.
    case statusPoll(pages: Int, intervalMilliseconds: Int, timeoutMilliseconds: Int)
    /// Wait for unsolicited ``ResponseCommand/printerPageIndex`` packets.
    case pageIndex(pages: Int, timeoutMilliseconds: Int)
    /// Retry `printEnd` until it is accepted, which doubles as the job's end.
    case printEndPoll(pages: Int, intervalMilliseconds: Int, timeoutMilliseconds: Int)
    /// Retry `pageEnd` until it is accepted.
    case pageEndAcknowledged(attempts: Int, delayMilliseconds: Int)
}

/// A complete, ordered description of a print run.
///
/// The plan is a value with no I/O in it, which is the point: the exact bytes a
/// given printer and design would receive can be asserted in a unit test, and
/// the same plan drives the simulator and real hardware alike.
public struct PrintPlan: Hashable, Sendable {
    public let family: PrintTaskFamily
    public let steps: [PrintStep]
    /// Pages the printer was told to expect.
    public let declaredPageCount: Int
    /// Whether the plan ends by sending `printEnd` itself.
    public let sendsPrintEnd: Bool

    public init(
        family: PrintTaskFamily,
        steps: [PrintStep],
        declaredPageCount: Int,
        sendsPrintEnd: Bool
    ) {
        self.family = family
        self.steps = steps
        self.declaredPageCount = declaredPageCount
        self.sendsPrintEnd = sendsPrintEnd
    }

    /// Every packet the plan sends, in order.
    ///
    /// Golden-packet tests compare against this, so a change to any family's
    /// flow shows up as a readable diff of command names rather than as a
    /// mystery regression on hardware.
    public var packets: [NiimbotPacket] {
        steps.compactMap { step in
            switch step {
            case let .send(packet): packet
            case let .sendIgnoringResponse(packet): packet
            case let .sendUntilAcknowledged(packet, _, _): packet
            case .awaitCompletion: nil
            }
        }
    }
}

/// Builds the packet sequence that prints a job on a given model.
public enum PrintPlanner {
    /// Plan a job.
    ///
    /// - Throws: ``ProtocolError/imageTooWide(columns:printheadPixels:)`` if a
    ///   page is wider than the head. Trying anyway wraps the design around the
    ///   label and wastes stock, so it is rejected before anything is sent.
    public static func plan(
        pages: [PrintPage],
        model: PrinterModelInfo,
        protocolVersion: Int? = nil,
        options: PrintOptions = PrintOptions()
    ) throws(ProtocolError) -> PrintPlan {
        // Compared against the unpadded width: a row travels as whole bytes, so
        // a 567-dot head legitimately receives 568 dots and ignores the last.
        for page in pages where page.image.unpaddedColumns > model.printheadPixels {
            throw .imageTooWide(
                columns: page.image.unpaddedColumns,
                printheadPixels: model.printheadPixels
            )
        }

        let family = model.printTaskFamily(protocolVersion: protocolVersion)
        let density = model.clampDensity(options.density)
        let totalPages = pages.reduce(0) { $0 + $1.copies }
        let head = model.printheadPixels

        var steps: [PrintStep] = []

        // --- Job set-up -------------------------------------------------
        switch family {
        case .d110mV4:
            steps.append(.send(PacketBuilder.setLabelType(options.labelType)))
            steps.append(.send(PacketBuilder.setDensity(density)))
            if let tubeType = options.tubeType, let width = options.tubeWidthMM {
                steps.append(.send(PacketBuilder.setTubeTypeAndWidth(type: tubeType, widthMM: width)))
            }
            if let halfCut = options.halfCut {
                steps.append(.send(PacketBuilder.setHalfCut(halfCut)))
            }
            steps.append(
                .send(
                    PacketBuilder.printStart(
                        totalPages: totalPages,
                        pageColor: options.pageColor,
                        speed: options.speed
                    )
                )
            )

        case .b1:
            steps.append(.send(PacketBuilder.setDensity(density)))
            steps.append(.send(PacketBuilder.setLabelType(options.labelType)))
            steps.append(
                .send(PacketBuilder.printStart(totalPages: totalPages, pageColor: options.pageColor))
            )

        case .h1s:
            steps.append(.send(PacketBuilder.setDensity(density)))
            steps.append(.send(PacketBuilder.setLabelType(options.labelType)))
            steps.append(.send(PacketBuilder.printStart(totalPages: totalPages)))

        case .d11V1, .d110, .b21V1, .b21L2B:
            steps.append(.send(PacketBuilder.setDensity(density)))
            steps.append(.send(PacketBuilder.setLabelType(options.labelType)))
            steps.append(.send(PacketBuilder.printStart()))
        }

        // --- Pages ------------------------------------------------------
        var pagesQueued = 0
        for page in pages {
            let image = page.image
            let rows = image.rowCount
            let columns = image.columns

            func imagePackets(countMode: InkCountMode, checkLines: Bool) -> [PrintStep] {
                PacketBuilder.imageDataPackets(
                    for: image,
                    printheadPixels: head,
                    countMode: countMode,
                    allowIndexedRows: options.allowIndexedRows,
                    emitCheckLines: checkLines
                ).map { .sendIgnoringResponse($0) }
            }

            switch family {
            case .b1:
                steps.append(.send(PacketBuilder.pageStart()))
                steps.append(
                    .send(PacketBuilder.setPageSize(rows: rows, columns: columns, copies: page.copies))
                )
                steps.append(contentsOf: imagePackets(countMode: .auto, checkLines: false))
                steps.append(.send(PacketBuilder.pageEnd()))
                pagesQueued += page.copies

            case .d110:
                steps.append(.send(PacketBuilder.printClear()))
                steps.append(.send(PacketBuilder.pageStart()))
                steps.append(.send(PacketBuilder.setPageSize(rows: rows, columns: columns)))
                steps.append(.send(PacketBuilder.printQuantity(page.copies)))
                steps.append(contentsOf: imagePackets(countMode: .auto, checkLines: false))
                steps.append(.send(PacketBuilder.pageEnd()))
                pagesQueued += page.copies
                // This family reports progress per page, so each page is waited
                // out before the next is queued.
                steps.append(
                    .awaitCompletion(
                        .statusPoll(
                            pages: pagesQueued,
                            intervalMilliseconds: options.statusPollIntervalMilliseconds,
                            timeoutMilliseconds: options.statusTimeoutMilliseconds
                        )
                    )
                )

            case .d11V1:
                steps.append(.send(PacketBuilder.printClear()))
                steps.append(.send(PacketBuilder.pageStart()))
                steps.append(.send(PacketBuilder.setPageSize(rows: rows)))
                steps.append(.send(PacketBuilder.printQuantity(page.copies)))
                steps.append(contentsOf: imagePackets(countMode: .auto, checkLines: false))
                steps.append(.send(PacketBuilder.pageEnd()))
                pagesQueued += page.copies

            case .b21V1:
                // Declares no copy count; the whole page is re-sent per copy.
                for _ in 0 ..< page.copies {
                    steps.append(.send(PacketBuilder.pageStart()))
                    steps.append(.send(PacketBuilder.setPageSize(rows: rows, columns: columns)))
                    steps.append(contentsOf: imagePackets(countMode: .total, checkLines: true))
                    steps.append(.send(PacketBuilder.pageEnd()))
                }
                pagesQueued += page.copies

            case .b21L2B:
                for _ in 0 ..< page.copies {
                    steps.append(
                        .sendUntilAcknowledged(
                            PacketBuilder.pageStart(), attempts: 5, delayMilliseconds: 500
                        )
                    )
                    steps.append(.send(PacketBuilder.setPageSize(rows: rows, columns: columns)))
                    steps.append(contentsOf: imagePackets(countMode: .total, checkLines: true))
                    steps.append(.send(PacketBuilder.pageEnd()))
                    steps.append(
                        .awaitCompletion(.pageEndAcknowledged(attempts: 20, delayMilliseconds: 500))
                    )
                }
                pagesQueued += page.copies

            case .d110mV4:
                // These drop the first packet after `printStart` over BLE, so a
                // status request is thrown away deliberately to absorb it.
                steps.append(.sendIgnoringResponse(PacketBuilder.printStatus()))
                steps.append(
                    .send(
                        PacketBuilder.setPageSizeExtended(
                            rows: rows, columns: columns, copies: page.copies
                        )
                    )
                )
                steps.append(contentsOf: imagePackets(countMode: .auto, checkLines: false))
                steps.append(.send(PacketBuilder.pageEnd()))
                pagesQueued += page.copies

            case .h1s:
                steps.append(.send(PacketBuilder.pageStart()))
                steps.append(
                    .send(
                        PacketBuilder.setPageSize(
                            rows: rows, columns: columns, copies: page.copies,
                            cutHeight: 0, cutType: 0
                        )
                    )
                )
                steps.append(contentsOf: imagePackets(countMode: .auto, checkLines: false))
                steps.append(.send(PacketBuilder.pageEnd()))
                pagesQueued += page.copies
            }
        }

        // --- Completion -------------------------------------------------
        var sendsPrintEnd = true
        switch family {
        case .b1, .d110mV4, .h1s:
            steps.append(
                .awaitCompletion(
                    .statusPoll(
                        pages: totalPages,
                        intervalMilliseconds: options.statusPollIntervalMilliseconds,
                        timeoutMilliseconds: options.statusTimeoutMilliseconds
                    )
                )
            )

        case .d110:
            // Already waited per page.
            break

        case .d11V1:
            steps.append(
                .awaitCompletion(
                    .pageIndex(
                        pages: totalPages,
                        timeoutMilliseconds: options.statusTimeoutMilliseconds
                    )
                )
            )

        case .b21V1:
            // Polling `printEnd` is itself how this family signals completion,
            // so the plan must not send another one afterwards.
            steps.append(
                .awaitCompletion(
                    .printEndPoll(
                        pages: totalPages,
                        intervalMilliseconds: options.statusPollIntervalMilliseconds,
                        timeoutMilliseconds: options.statusTimeoutMilliseconds
                    )
                )
            )
            sendsPrintEnd = false

        case .b21L2B:
            // Each page was acknowledged as it finished.
            break
        }

        if sendsPrintEnd {
            steps.append(.send(PacketBuilder.printEnd()))
        }

        if family == .d110mV4 {
            // These drop the first packet after `printEnd` too.
            steps.append(.sendIgnoringResponse(PacketBuilder.heartbeat(.advanced1)))
        }

        return PrintPlan(
            family: family,
            steps: steps,
            declaredPageCount: totalPages,
            sendsPrintEnd: sendsPrintEnd
        )
    }
}
