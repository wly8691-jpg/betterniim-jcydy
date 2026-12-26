import Foundation
import NiimbotKit

/// Reduces greyscale to the one bit a thermal head can print.
///
/// A thermal printer has no greys, so every photograph, gradient and
/// anti-aliased glyph edge has to become a pattern of dots. Which algorithm is
/// right depends entirely on the content: text and clipart want a hard
/// threshold, because error diffusion turns crisp glyph edges into fuzz;
/// photographs want diffusion, because a threshold flattens them into blobs.
public enum Ditherer {
    /// Convert a greyscale plane, where `0` is black and `1` is white.
    ///
    /// - Parameters:
    ///   - luminance: row-major samples in `0...1`.
    ///   - threshold: the cut point, and a bias for the diffusing modes.
    public static func dither(
        luminance: [Double],
        width: Int,
        height: Int,
        mode: DitherMode,
        threshold: Double = 0.5
    ) -> MonochromeBitmap {
        guard width > 0, height > 0, luminance.count == width * height else {
            return MonochromeBitmap(width: max(0, width), height: max(0, height))
        }

        return switch mode {
        case .none, .threshold:
            applyThreshold(luminance, width: width, height: height, threshold: threshold)
        case .bayer:
            applyOrdered(luminance, width: width, height: height, threshold: threshold)
        case .floydSteinberg:
            diffuse(luminance, width: width, height: height, kernel: .floydSteinberg, threshold: threshold)
        case .atkinson:
            diffuse(luminance, width: width, height: height, kernel: .atkinson, threshold: threshold)
        case .sierraLite:
            diffuse(luminance, width: width, height: height, kernel: .sierraLite, threshold: threshold)
        }
    }

    // MARK: - Threshold

    static func applyThreshold(
        _ luminance: [Double],
        width: Int,
        height: Int,
        threshold: Double
    ) -> MonochromeBitmap {
        var pixels = [Bool](repeating: false, count: width * height)
        for index in 0 ..< luminance.count {
            pixels[index] = luminance[index] < threshold
        }
        return MonochromeBitmap(width: width, height: height, pixels: pixels)
            ?? MonochromeBitmap(width: width, height: height)
    }

    // MARK: - Ordered

    /// The 8×8 Bayer matrix, normalised to `0...1` when divided by 64.
    static let bayer8: [Int] = [
        0, 32, 8, 40, 2, 34, 10, 42,
        48, 16, 56, 24, 50, 18, 58, 26,
        12, 44, 4, 36, 14, 46, 6, 38,
        60, 28, 52, 20, 62, 30, 54, 22,
        3, 35, 11, 43, 1, 33, 9, 41,
        51, 19, 59, 27, 49, 17, 57, 25,
        15, 47, 7, 39, 13, 45, 5, 37,
        63, 31, 55, 23, 61, 29, 53, 21,
    ]

    static func applyOrdered(
        _ luminance: [Double],
        width: Int,
        height: Int,
        threshold: Double
    ) -> MonochromeBitmap {
        var pixels = [Bool](repeating: false, count: width * height)
        // Centre the matrix on the requested threshold so the control still
        // lightens and darkens the result rather than doing nothing.
        let bias = threshold - 0.5
        for y in 0 ..< height {
            for x in 0 ..< width {
                let cell = Double(bayer8[(y % 8) * 8 + (x % 8)]) / 64.0
                pixels[y * width + x] = luminance[y * width + x] < cell + bias
            }
        }
        return MonochromeBitmap(width: width, height: height, pixels: pixels)
            ?? MonochromeBitmap(width: width, height: height)
    }

    // MARK: - Error diffusion

    /// Where a pixel's quantisation error is pushed, and in what proportion.
    struct DiffusionKernel: Sendable {
        /// `(dx, dy, weight)` triples, with weights summing to `divisor`.
        let taps: [(dx: Int, dy: Int, weight: Double)]
        let divisor: Double

        static let floydSteinberg = DiffusionKernel(
            taps: [(1, 0, 7), (-1, 1, 3), (0, 1, 5), (1, 1, 1)],
            divisor: 16
        )

        /// Atkinson passes on only three-quarters of the error, which loses some
        /// shadow detail but keeps small prints from turning muddy.
        static let atkinson = DiffusionKernel(
            taps: [(1, 0, 1), (2, 0, 1), (-1, 1, 1), (0, 1, 1), (1, 1, 1), (0, 2, 1)],
            divisor: 8
        )

        static let sierraLite = DiffusionKernel(
            taps: [(1, 0, 2), (-1, 1, 1), (0, 1, 1)],
            divisor: 4
        )
    }

    static func diffuse(
        _ luminance: [Double],
        width: Int,
        height: Int,
        kernel: DiffusionKernel,
        threshold: Double
    ) -> MonochromeBitmap {
        var working = luminance
        var pixels = [Bool](repeating: false, count: width * height)

        for y in 0 ..< height {
            // Serpentine scanning: alternate rows run right to left, which
            // breaks up the diagonal worm patterns a single direction produces
            // on flat areas.
            let reversed = y % 2 == 1
            let columns = reversed ? Array((0 ..< width).reversed()) : Array(0 ..< width)

            for x in columns {
                let index = y * width + x
                let old = working[index]
                let isInk = old < threshold
                pixels[index] = isInk
                let new = isInk ? 0.0 : 1.0
                let error = old - new

                for tap in kernel.taps {
                    let dx = reversed ? -tap.dx : tap.dx
                    let nx = x + dx
                    let ny = y + tap.dy
                    guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                    working[ny * width + nx] += error * tap.weight / kernel.divisor
                }
            }
        }

        return MonochromeBitmap(width: width, height: height, pixels: pixels)
            ?? MonochromeBitmap(width: width, height: height)
    }

    // MARK: - Preprocessing

    /// Apply brightness, contrast and inversion before dithering.
    ///
    /// Doing this on the greyscale plane rather than after thresholding is what
    /// makes the controls useful: adjusting a one-bit image can only ever
    /// destroy information.
    public static func adjust(
        _ luminance: [Double],
        brightness: Double = 0,
        contrast: Double = 1,
        invert: Bool = false
    ) -> [Double] {
        luminance.map { sample in
            var value = (sample - 0.5) * contrast + 0.5 + brightness
            if invert { value = 1 - value }
            return min(1, max(0, value))
        }
    }

    /// Drop near-white pixels to pure white.
    ///
    /// A logo saved as a JPEG has a background of not-quite-white pixels that a
    /// diffusing dither renders as a faint speckled block. This clamps them.
    public static func removeBackground(
        _ luminance: [Double],
        cutoff: Double = 0.9
    ) -> [Double] {
        luminance.map { $0 >= cutoff ? 1 : $0 }
    }
}
