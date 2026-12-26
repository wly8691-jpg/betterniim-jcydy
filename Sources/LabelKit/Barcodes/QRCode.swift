import CoreGraphics
import CoreImage
import Foundation

/// A QR code as a square grid of modules.
public struct QRMatrix: Hashable, Sendable {
    /// Modules per side, excluding any quiet zone.
    public let size: Int
    /// Row-major, `true` where the module is dark.
    public let modules: [Bool]

    public init?(size: Int, modules: [Bool]) {
        guard size > 0, modules.count == size * size else { return nil }
        self.size = size
        self.modules = modules
    }

    public subscript(x: Int, y: Int) -> Bool {
        guard x >= 0, x < size, y >= 0, y < size else { return false }
        return modules[y * size + x]
    }

    /// This matrix surrounded by `width` modules of blank.
    ///
    /// A QR code without its quiet zone often will not scan, and on a printed
    /// label there is nothing else to provide one.
    public func withQuietZone(_ width: Int) -> QRMatrix {
        guard width > 0 else { return self }
        let padded = size + width * 2
        var result = [Bool](repeating: false, count: padded * padded)
        for y in 0 ..< size {
            for x in 0 ..< size where self[x, y] {
                result[(y + width) * padded + (x + width)] = true
            }
        }
        return QRMatrix(size: padded, modules: result) ?? self
    }

    /// Render as ASCII, for readable test output.
    public func asciiRows() -> [String] {
        (0 ..< size).map { y in
            String((0 ..< size).map { x in self[x, y] ? "#" : "." })
        }
    }
}

/// Builds QR codes.
///
/// The symbol itself comes from Core Image, which is present on every platform
/// BetterNiim targets and is the same generator the system uses everywhere else.
/// What this adds is reading the result back as a module grid rather than as an
/// image: a QR code scaled as a bitmap lands its modules on fractional dots and
/// prints as a smeared, unscannable square, whereas a grid can be drawn with
/// each module snapped to whole dots.
public enum QRCodeGenerator {
    public enum QRError: Error, Hashable, Sendable {
        case empty
        case valueTooLong(bytes: Int)
        case generationFailed
    }

    /// Largest payload a QR code can hold, at the lowest error correction.
    public static let maximumByteCount = 2953

    public static func generate(
        _ value: String,
        correctionLevel: QRCorrectionLevel = .medium
    ) throws(QRError) -> QRMatrix {
        guard !value.isEmpty else { throw .empty }
        let data = Data(value.utf8)
        guard data.count <= maximumByteCount else { throw .valueTooLong(bytes: data.count) }

        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { throw .generationFailed }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue(correctionLevel.rawValue, forKey: "inputCorrectionLevel")

        guard let output = filter.outputImage else { throw .generationFailed }

        // Core Image hands back one pixel per module, so the extent is the module
        // count directly — including the one-module quiet zone it adds, which is
        // trimmed here so callers control their own.
        let extent = output.extent
        let width = Int(extent.width.rounded())
        let height = Int(extent.height.rounded())
        guard width > 0, width == height else { throw .generationFailed }

        let context = CIContext(options: [.useSoftwareRenderer: true])
        guard let cgImage = context.createCGImage(output, from: extent) else {
            throw .generationFailed
        }

        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.linearGray),
              let bitmapContext = CGContext(
                  data: &pixels,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: width,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.none.rawValue
              )
        else { throw .generationFailed }

        bitmapContext.interpolationQuality = .none
        bitmapContext.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Dark modules are near-black. The midpoint is a safe threshold because
        // there is nothing between black and white in the source.
        var modules = [Bool](repeating: false, count: width * height)
        for index in 0 ..< pixels.count {
            modules[index] = pixels[index] < 128
        }

        guard let full = QRMatrix(size: width, modules: modules) else { throw .generationFailed }
        return trimQuietZone(full)
    }

    /// Remove any uniform blank border, leaving the symbol itself.
    static func trimQuietZone(_ matrix: QRMatrix) -> QRMatrix {
        var inset = 0
        while inset * 2 < matrix.size {
            var edgeIsBlank = true
            for offset in inset ..< (matrix.size - inset) {
                if matrix[offset, inset] || matrix[offset, matrix.size - 1 - inset]
                    || matrix[inset, offset] || matrix[matrix.size - 1 - inset, offset]
                {
                    edgeIsBlank = false
                    break
                }
            }
            if edgeIsBlank { inset += 1 } else { break }
        }
        guard inset > 0 else { return matrix }

        let trimmed = matrix.size - inset * 2
        guard trimmed > 0 else { return matrix }
        var modules = [Bool](repeating: false, count: trimmed * trimmed)
        for y in 0 ..< trimmed {
            for x in 0 ..< trimmed where matrix[x + inset, y + inset] {
                modules[y * trimmed + x] = true
            }
        }
        return QRMatrix(size: trimmed, modules: modules) ?? matrix
    }
}
