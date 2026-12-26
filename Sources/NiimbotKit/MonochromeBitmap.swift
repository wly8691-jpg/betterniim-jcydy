import Foundation

/// A one-bit-per-pixel image, row-major, origin top-left.
///
/// Thermal printers burn or they don't; there is no grey. Everything upstream —
/// text, clipart, photographs — is reduced to one of these before it reaches
/// the protocol layer, which keeps the wire format's only input a plain value
/// type with no graphics framework behind it.
public struct MonochromeBitmap: Hashable, Sendable {
    public let width: Int
    public let height: Int

    /// One entry per pixel, `true` where the head should fire.
    public private(set) var pixels: [Bool]

    /// An all-white bitmap.
    public init(width: Int, height: Int) {
        precondition(width >= 0 && height >= 0, "bitmap dimensions must be non-negative")
        self.width = width
        self.height = height
        pixels = Array(repeating: false, count: width * height)
    }

    /// Wrap an existing pixel array.
    public init?(width: Int, height: Int, pixels: [Bool]) {
        guard width >= 0, height >= 0, pixels.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// Build from an ASCII picture, one character per pixel.
    ///
    /// Any character other than a space or `.` is ink. This exists for tests and
    /// for the golden-packet fixtures, where a readable literal beats a byte
    /// array nobody can check by eye. Rows shorter than the widest are padded.
    public init(ascii rows: [String]) {
        let width = rows.map(\.count).max() ?? 0
        var pixels = [Bool]()
        pixels.reserveCapacity(width * rows.count)
        for row in rows {
            var count = 0
            for character in row {
                pixels.append(character != " " && character != ".")
                count += 1
            }
            pixels.append(contentsOf: Array(repeating: false, count: width - count))
        }
        self.width = width
        height = rows.count
        self.pixels = pixels
    }

    public subscript(x: Int, y: Int) -> Bool {
        get {
            guard x >= 0, x < width, y >= 0, y < height else { return false }
            return pixels[y * width + x]
        }
        set {
            guard x >= 0, x < width, y >= 0, y < height else { return }
            pixels[y * width + x] = newValue
        }
    }

    /// Whether every pixel is white.
    public var isBlank: Bool { !pixels.contains(true) }

    /// How many pixels would fire.
    public var inkCount: Int { pixels.lazy.filter { $0 }.count }

    /// Fraction of the area that is ink, in `0...1`.
    ///
    /// Used to warn before a print that will drain the battery or overheat the head.
    public var coverage: Double {
        guard !pixels.isEmpty else { return 0 }
        return Double(inkCount) / Double(pixels.count)
    }

    /// This bitmap rotated a quarter turn clockwise.
    public func rotatedClockwise() -> MonochromeBitmap {
        var result = MonochromeBitmap(width: height, height: width)
        for y in 0 ..< height {
            for x in 0 ..< width where self[x, y] {
                result[height - 1 - y, x] = true
            }
        }
        return result
    }

    /// This bitmap with every pixel flipped.
    public func inverted() -> MonochromeBitmap {
        var result = self
        result.pixels = pixels.map(!)
        return result
    }

    /// The tightest rectangle containing every ink pixel, or `nil` if blank.
    ///
    /// Reported as `(x, y, width, height)`. Used to warn a teacher when their
    /// design overflows the label, and to trim continuous-tape jobs to length.
    public var inkBounds: (x: Int, y: Int, width: Int, height: Int)? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0 ..< height {
            for x in 0 ..< width where self[x, y] {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return (minX, minY, maxX - minX + 1, maxY - minY + 1)
    }

    /// Render as ASCII, the inverse of ``init(ascii:)``.
    ///
    /// Test failures print this, which turns "expected 4096 bytes, got 4096
    /// different bytes" into a picture of what actually went wrong.
    public func asciiRows(ink: Character = "#", paper: Character = ".") -> [String] {
        (0 ..< height).map { y in
            String((0 ..< width).map { x in self[x, y] ? ink : paper })
        }
    }
}
