import Foundation
import Testing

@testable import NiimbotKit

@Suite("Monochrome bitmaps")
struct MonochromeBitmapTests {
    @Test("An ASCII picture round-trips through the bitmap")
    func asciiRoundTrip() {
        let rows = [
            "..##..",
            ".####.",
            "##..##",
        ]
        let bitmap = MonochromeBitmap(ascii: rows)
        #expect(bitmap.width == 6)
        #expect(bitmap.height == 3)
        #expect(bitmap.asciiRows() == rows)
    }

    @Test("Short rows in an ASCII picture are padded with paper")
    func padsShortRows() {
        let bitmap = MonochromeBitmap(ascii: ["####", "#"])
        #expect(bitmap.width == 4)
        #expect(bitmap.asciiRows() == ["####", "#..."])
    }

    @Test("Reading outside the bitmap gives paper rather than trapping")
    func outOfBoundsIsPaper() {
        var bitmap = MonochromeBitmap(width: 2, height: 2)
        bitmap[0, 0] = true
        #expect(bitmap[0, 0])
        #expect(!bitmap[-1, 0])
        #expect(!bitmap[5, 5])
        // Writing outside is silently ignored, not a crash.
        bitmap[9, 9] = true
        #expect(bitmap.inkCount == 1)
    }

    @Test("Ink count and coverage describe how much the head will burn")
    func coverage() {
        let bitmap = MonochromeBitmap(ascii: ["##..", "....."])
        #expect(bitmap.inkCount == 2)
        #expect(abs(bitmap.coverage - 0.2) < 0.0001)

        #expect(MonochromeBitmap(width: 4, height: 4).isBlank)
        #expect(MonochromeBitmap(width: 0, height: 0).coverage == 0)
    }

    @Test("Rotating clockwise moves the top-left pixel to the top-right")
    func rotation() {
        let bitmap = MonochromeBitmap(ascii: [
            "#..",
            "...",
        ])
        let rotated = bitmap.rotatedClockwise()
        #expect(rotated.width == 2)
        #expect(rotated.height == 3)
        #expect(rotated.asciiRows() == [".#", "..", ".."])
    }

    @Test("Rotating four times returns the original")
    func rotationIsCyclic() {
        let bitmap = MonochromeBitmap(ascii: ["#.#", ".#.", "##."])
        let spun = bitmap.rotatedClockwise().rotatedClockwise()
            .rotatedClockwise().rotatedClockwise()
        #expect(spun == bitmap)
    }

    @Test("Inverting flips every pixel")
    func inversion() {
        let bitmap = MonochromeBitmap(ascii: ["#.", ".#"])
        #expect(bitmap.inverted().asciiRows() == [".#", "#."])
        #expect(bitmap.inverted().inverted() == bitmap)
    }

    @Test("Ink bounds find the tightest box around the drawing")
    func inkBounds() {
        let bitmap = MonochromeBitmap(ascii: [
            ".....",
            "..##.",
            "..#..",
            ".....",
        ])
        let bounds = bitmap.inkBounds
        #expect(bounds?.x == 2)
        #expect(bounds?.y == 1)
        #expect(bounds?.width == 2)
        #expect(bounds?.height == 2)

        #expect(MonochromeBitmap(width: 3, height: 3).inkBounds == nil)
    }

    @Test("A pixel array of the wrong length is refused")
    func rejectsBadPixelCount() {
        #expect(MonochromeBitmap(width: 2, height: 2, pixels: [true]) == nil)
        #expect(MonochromeBitmap(width: 2, height: 2, pixels: Array(repeating: false, count: 4)) != nil)
    }
}

@Suite("Image encoding")
struct ImageEncoderTests {
    @Test("A blank page is one run of blank rows")
    func blankPage() {
        let encoded = ImageEncoder.encode(MonochromeBitmap(width: 16, height: 10))
        #expect(encoded.columns == 16)
        #expect(encoded.rowCount == 10)
        #expect(encoded.rows.count == 1)
        #expect(encoded.rows[0].kind == .blank)
        #expect(encoded.rows[0].repeatCount == 10)
        #expect(encoded.totalInkCount == 0)
    }

    @Test("Width is padded up to a whole number of bytes")
    func padsToByteBoundary() {
        let encoded = ImageEncoder.encode(MonochromeBitmap(width: 13, height: 1))
        #expect(encoded.columns == 16)
    }

    @Test("Pixels are packed most significant bit leftmost")
    func bitOrder() {
        // A single ink pixel in the leftmost column must set the top bit.
        var bitmap = MonochromeBitmap(width: 8, height: 1)
        bitmap[0, 0] = true
        let encoded = ImageEncoder.encode(bitmap)
        guard case let .pixels(packed) = encoded.rows[0].kind else {
            Issue.record("expected a pixel row")
            return
        }
        #expect(packed == [0x80])

        var right = MonochromeBitmap(width: 8, height: 1)
        right[7, 0] = true
        guard case let .pixels(rightPacked) = ImageEncoder.encode(right).rows[0].kind else {
            Issue.record("expected a pixel row")
            return
        }
        #expect(rightPacked == [0x01])
    }

    @Test("Identical consecutive rows collapse into one run")
    func collapsesIdenticalRows() {
        let bitmap = MonochromeBitmap(ascii: Array(repeating: "########", count: 5))
        let encoded = ImageEncoder.encode(bitmap)
        #expect(encoded.rows.count == 1)
        #expect(encoded.rows[0].repeatCount == 5)
        #expect(encoded.rows[0].blackPixelCount == 8)
        #expect(encoded.totalInkCount == 40)
    }

    @Test("A run longer than 255 rows is split so the repeat byte can express it")
    func splitsLongRuns() {
        // This is the bug that makes a tall label print its top strip and then
        // garbage: 300 wraps to 44 in a one-byte repeat field.
        let encoded = ImageEncoder.encode(MonochromeBitmap(width: 8, height: 300))

        for row in encoded.rows {
            #expect(
                row.repeatCount <= ImageEncoder.maximumRepeatCount,
                "a repeat of \(row.repeatCount) cannot fit in one byte"
            )
        }

        let covered = encoded.rows
            .filter { $0.kind != .checkpoint }
            .reduce(0) { $0 + $1.repeatCount }
        #expect(covered == 300, "every row must still be accounted for")
    }

    @Test("Split runs stay contiguous and in order")
    func splitRunsAreContiguous() {
        let encoded = ImageEncoder.encode(MonochromeBitmap(width: 8, height: 700))
        var expectedNext = 0
        for row in encoded.rows where row.kind != .checkpoint {
            #expect(row.rowNumber == expectedNext)
            expectedNext += row.repeatCount
        }
        #expect(expectedNext == 700)
    }

    @Test("A checkpoint is emitted every 200 rows")
    func checkpoints() {
        let encoded = ImageEncoder.encode(MonochromeBitmap(width: 8, height: 450))
        let checkpoints = encoded.rows.filter { $0.kind == .checkpoint }
        #expect(checkpoints.map(\.rowNumber) == [199, 399])
    }

    @Test("No checkpoint is emitted on the very last row")
    func noTrailingCheckpoint() {
        let encoded = ImageEncoder.encode(MonochromeBitmap(width: 8, height: 200))
        #expect(!encoded.rows.contains { $0.kind == .checkpoint })
    }

    @Test("Left-feeding models get the design rotated a quarter turn")
    func rotatesForLeftFeed() {
        let bitmap = MonochromeBitmap(ascii: [
            "##########",
            "..........",
            "..........",
        ])
        let top = ImageEncoder.encode(bitmap, direction: .top)
        let left = ImageEncoder.encode(bitmap, direction: .left)

        #expect(top.rowCount == 3)
        #expect(left.rowCount == 10, "rotation exchanges the axes")
        #expect(left.columns == 8, "3 columns pads to one byte")
    }

    @Test("Rows alternating between ink and blank produce alternating runs")
    func alternatingRows() {
        let bitmap = MonochromeBitmap(ascii: ["########", "........", "########"])
        let encoded = ImageEncoder.encode(bitmap)
        #expect(encoded.rows.count == 3)
        #expect(encoded.rows.map(\.kind.isBlank) == [false, true, false])
        #expect(encoded.pixelRowCount == 2)
    }

    @Test("An empty bitmap encodes to nothing rather than crashing")
    func emptyBitmap() {
        let encoded = ImageEncoder.encode(MonochromeBitmap(width: 0, height: 0))
        #expect(encoded.rows.isEmpty)
        #expect(encoded.rowCount == 0)
    }

    @Test("Pixel indices are big-endian positions of the ink bits")
    func pixelIndices() {
        // 0x80 is bit 0; 0x01 in the second byte is bit 15.
        #expect(ImageEncoder.pixelIndices(in: [0x80, 0x01]) == [0x00, 0x00, 0x00, 0x0F])
        #expect(ImageEncoder.pixelIndices(in: [0x00, 0x00]).isEmpty)
    }
}

@Suite("Ink counts")
struct InkCountTests {
    @Test("Split mode counts each third of the print head separately")
    func splitMode() {
        // A B1 head is 384 dots, so a third is 16 bytes.
        var packed = [UInt8](repeating: 0, count: 48)
        packed[0] = 0xFF // first third
        packed[20] = 0xFF // second third
        packed[40] = 0xFF // third third

        let counts = InkCounts.count(packed, printheadPixels: 384, mode: .split)
        #expect(counts.total == 24)
        #expect(counts.partsArray == [8, 8, 8])
    }

    @Test("Total mode reports a little-endian total in the last two bytes")
    func totalMode() {
        let packed = [UInt8](repeating: 0xFF, count: 48) // 384 ink pixels
        let counts = InkCounts.count(packed, printheadPixels: 384, mode: .total)
        #expect(counts.total == 384)
        // 384 == 0x0180, stored as [0, low, high].
        #expect(counts.partsArray == [0, 0x80, 0x01])
    }

    @Test("Auto mode falls back to a total when the row is wider than three chunks")
    func autoFallsBack() {
        let packed = [UInt8](repeating: 0xFF, count: 200)
        let counts = InkCounts.count(packed, printheadPixels: 384, mode: .auto)
        #expect(counts.total == 1600)
        #expect(counts.partsArray[0] == 0, "the total form leaves the first byte clear")
    }

    @Test("A third with more than 255 ink pixels saturates rather than wrapping")
    func saturates() {
        // A wrapped count reads to the firmware as a nearly blank row, and it
        // skips the line — so saturating is the safe direction.
        let packed = [UInt8](repeating: 0xFF, count: 120)
        let counts = InkCounts.count(packed, printheadPixels: 2880, mode: .split)
        #expect(counts.partsArray.allSatisfy { $0 <= 255 })
        #expect(counts.partsArray.contains(255))
    }

    @Test("An empty row counts nothing")
    func emptyRow() {
        let counts = InkCounts.count([], printheadPixels: 384, mode: .auto)
        #expect(counts.total == 0)
        #expect(counts.partsArray == [0, 0, 0])
    }

    @Test("Counts are equatable and hashable by their parts")
    func equatable() {
        let a = InkCounts(total: 3, parts: (1, 1, 1))
        let b = InkCounts(total: 3, parts: (1, 1, 1))
        let c = InkCounts(total: 3, parts: (1, 2, 0))
        #expect(a == b)
        #expect(a != c)
        #expect(Set([a, b, c]).count == 2)
    }
}

private extension EncodedRow.Kind {
    var isBlank: Bool { self == .blank }
}
