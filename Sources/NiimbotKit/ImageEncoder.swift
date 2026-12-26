import Foundation

/// One line of the encoded page.
public struct EncodedRow: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// No ink on this line.
        case blank
        /// Packed pixels, most significant bit leftmost, padded to whole bytes.
        case pixels([UInt8])
        /// A mid-page synchronisation marker. Only some families send these.
        case checkpoint
    }

    public let kind: Kind
    /// Index of the first line this run covers.
    public let rowNumber: Int
    /// How many consecutive identical lines this run stands for.
    public let repeatCount: Int
    /// Ink pixels in one line of the run.
    public let blackPixelCount: Int

    public init(kind: Kind, rowNumber: Int, repeatCount: Int, blackPixelCount: Int) {
        self.kind = kind
        self.rowNumber = rowNumber
        self.repeatCount = repeatCount
        self.blackPixelCount = blackPixelCount
    }
}

/// A page reduced to the runs the printer consumes.
public struct EncodedImage: Hashable, Sendable {
    /// Width in dots, padded up to a multiple of eight.
    ///
    /// This is what goes on the wire, because a row is transmitted as whole
    /// bytes. It can exceed the print head by up to seven dots, which the
    /// hardware simply ignores.
    public let columns: Int
    /// Width in dots before byte padding — the real width of the design.
    ///
    /// Kept separately because comparing the *padded* width against the print
    /// head would refuse a full-width design on every model whose head is not a
    /// multiple of eight dots: the B1 Pro at 567, the B21 Pro at 591, the M3 at
    /// 851, and a dozen more.
    public let unpaddedColumns: Int
    /// Height in dots.
    public let rows: [EncodedRow]
    /// Number of lines the page occupies, before run-length collapsing.
    public let rowCount: Int

    public init(columns: Int, unpaddedColumns: Int? = nil, rowCount: Int, rows: [EncodedRow]) {
        self.columns = columns
        self.unpaddedColumns = unpaddedColumns ?? columns
        self.rowCount = rowCount
        self.rows = rows
    }

    /// Total ink pixels across the page.
    public var totalInkCount: Int {
        rows.reduce(0) { $0 + $1.blackPixelCount * $1.repeatCount }
    }

    /// Rows that actually carry pixels, ignoring blanks and checkpoints.
    public var pixelRowCount: Int {
        rows.reduce(0) { partial, row in
            if case .pixels = row.kind { return partial + row.repeatCount }
            return partial
        }
    }
}

/// Turns a bitmap into printer rows.
///
/// Two things happen here that matter for correctness rather than speed:
///
/// * **Rotation.** Narrow-format models mount the head across the tape, so a
///   design for them is rotated a quarter turn before being cut into rows.
/// * **Run splitting.** A run is expressed with a one-byte repeat count. A tall
///   blank area is longer than 255 lines more often than one might expect — a
///   40 mm gap at 203 dpi is 320 lines — so runs are split at 255 rather than
///   silently wrapping, which is what produces a page that prints its top strip
///   and then garbage.
public enum ImageEncoder {
    /// Largest run a single packet's one-byte repeat field can express.
    public static let maximumRepeatCount = 255

    /// Interval at which families that use them emit a synchronisation marker.
    public static let checkpointInterval = 200

    public static func encode(
        _ bitmap: MonochromeBitmap,
        direction: PrintDirection = .top
    ) -> EncodedImage {
        let source = direction.requiresRotation ? bitmap.rotatedClockwise() : bitmap
        let unpaddedColumns = source.width
        let rowCount = source.height
        let columns = (unpaddedColumns + 7) / 8 * 8
        let bytesPerRow = columns / 8

        guard rowCount > 0, columns > 0 else {
            return EncodedImage(
                columns: columns,
                unpaddedColumns: unpaddedColumns,
                rowCount: rowCount,
                rows: []
            )
        }

        var runs: [EncodedRow] = []
        var pendingKind: EncodedRow.Kind?
        var pendingStart = 0
        var pendingLength = 0
        var pendingInk = 0

        func flushPending() {
            guard let kind = pendingKind, pendingLength > 0 else { return }
            // Split into chunks the repeat byte can express.
            var offset = 0
            while offset < pendingLength {
                let chunk = min(maximumRepeatCount, pendingLength - offset)
                runs.append(
                    EncodedRow(
                        kind: kind,
                        rowNumber: pendingStart + offset,
                        repeatCount: chunk,
                        blackPixelCount: pendingInk
                    )
                )
                offset += chunk
            }
            pendingKind = nil
            pendingLength = 0
        }

        for y in 0 ..< rowCount {
            var packed = [UInt8](repeating: 0, count: bytesPerRow)
            var ink = 0
            for x in 0 ..< unpaddedColumns where source[x, y] {
                packed[x >> 3] |= 0x80 >> UInt8(x & 7)
                ink += 1
            }

            let kind: EncodedRow.Kind = ink == 0 ? .blank : .pixels(packed)

            if let current = pendingKind, current == kind {
                pendingLength += 1
            } else {
                flushPending()
                pendingKind = kind
                pendingStart = y
                pendingLength = 1
                pendingInk = ink
            }

            // Checkpoints are positional, not run-based, so they interrupt a run.
            if y % checkpointInterval == checkpointInterval - 1, y != rowCount - 1 {
                flushPending()
                runs.append(
                    EncodedRow(kind: .checkpoint, rowNumber: y, repeatCount: 0, blackPixelCount: 0)
                )
            }
        }
        flushPending()

        return EncodedImage(
            columns: columns,
            unpaddedColumns: unpaddedColumns,
            rowCount: rowCount,
            rows: runs
        )
    }

    /// Expand a packed row into the big-endian pixel indices the indexed packet carries.
    public static func pixelIndices(in packed: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        for (byteIndex, byte) in packed.enumerated() where byte != 0 {
            for bit in 0 ..< 8 where byte & (0x80 >> UInt8(bit)) != 0 {
                out.append(contentsOf: UInt16(byteIndex * 8 + bit).bigEndianBytes)
            }
        }
        return out
    }
}

/// How the three ink-count bytes in a bitmap packet are filled.
///
/// The firmware uses them to sanity-check the row it just received. Different
/// families expect different meanings for the same three bytes, and getting it
/// wrong makes a printer drop rows or shut down mid-page.
public enum InkCountMode: String, Hashable, Sendable, CaseIterable {
    /// Counts for each horizontal third of the print head.
    case split
    /// A single little-endian total in the last two bytes.
    case total
    /// Use `split` when the row fits in three chunks, `total` otherwise.
    case auto
}

/// The three ink-count bytes of a bitmap packet, plus the total they describe.
public struct InkCounts: Hashable, Sendable {
    public let total: Int
    public let parts: (UInt8, UInt8, UInt8)

    public init(total: Int, parts: (UInt8, UInt8, UInt8)) {
        self.total = total
        self.parts = parts
    }

    public var partsArray: [UInt8] { [parts.0, parts.1, parts.2] }

    public static func == (lhs: InkCounts, rhs: InkCounts) -> Bool {
        lhs.total == rhs.total && lhs.partsArray == rhs.partsArray
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(total)
        hasher.combine(partsArray)
    }

    /// Count ink in `packed`, laid out as the given mode requires.
    ///
    /// In split mode the head is divided into three equal byte ranges and each
    /// gets its own count. A count above 255 cannot be expressed, so it
    /// saturates rather than wrapping — a wrapped count reads to the firmware
    /// as a nearly blank row and it skips the line.
    public static func count(
        _ packed: [UInt8],
        printheadPixels: Int,
        mode: InkCountMode = .auto
    ) -> InkCounts {
        var total = 0
        for byte in packed { total += byte.nonzeroBitCount }

        let chunkSize = max(printheadPixels / 8 / 3, 1)
        let fitsInThirds = packed.count <= chunkSize * 3

        let useSplit: Bool = switch mode {
        case .total: false
        case .split: fitsInThirds
        case .auto: fitsInThirds
        }

        guard useSplit else {
            let bytes = UInt16(clamping: total).bigEndianBytes
            // Little-endian in the last two bytes: [0, low, high].
            return InkCounts(total: total, parts: (0, bytes[1], bytes[0]))
        }

        var thirds = [0, 0, 0]
        for (index, byte) in packed.enumerated() where byte != 0 {
            let chunk = min(index / chunkSize, 2)
            thirds[chunk] += byte.nonzeroBitCount
        }
        return InkCounts(
            total: total,
            parts: (
                UInt8(clamping: thirds[0]),
                UInt8(clamping: thirds[1]),
                UInt8(clamping: thirds[2])
            )
        )
    }
}
