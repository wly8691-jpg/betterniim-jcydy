import CoreGraphics
import Foundation
import ImageIO
import NiimbotKit
import UniformTypeIdentifiers

/// A greyscale image as plain samples.
public struct GrayscaleImage: Hashable, Sendable {
    public let width: Int
    public let height: Int
    /// Row-major luminance in `0...1`, where `0` is black.
    public let samples: [Double]

    public init?(width: Int, height: Int, samples: [Double]) {
        guard width > 0, height > 0, samples.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.samples = samples
    }

    public subscript(x: Int, y: Int) -> Double {
        guard x >= 0, x < width, y >= 0, y < height else { return 1 }
        return samples[y * width + x]
    }
}

/// Decoding, resampling and re-encoding for the image element.
public enum ImageLoader {
    /// Largest source image accepted, in pixels.
    ///
    /// A modern phone photograph is far larger than any label needs, and
    /// decoding it at full size on an iPad wastes memory to no benefit — the
    /// result is about to be reduced to a few hundred dots either way.
    public static let maximumSourcePixels = 4096 * 4096

    /// Decode image data to greyscale.
    ///
    /// Alpha is composited over white, so a transparent PNG logo prints as its
    /// artwork rather than as a black rectangle.
    public static func loadGrayscale(_ data: Data) -> GrayscaleImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return convert(image)
    }

    /// Convert a `CGImage` to greyscale samples.
    public static func convert(_ image: CGImage) -> GrayscaleImage? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0, width * height <= maximumSourcePixels else { return nil }

        var pixels = [UInt8](repeating: 255, count: width * height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.linearGray),
              let context = CGContext(
                  data: &pixels,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: width,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.none.rawValue
              )
        else { return nil }

        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let samples = pixels.map { Double($0) / 255 }
        return GrayscaleImage(width: width, height: height, samples: samples)
    }

    /// Resample to a target size, optionally letterboxing to keep proportions.
    ///
    /// Box filtering rather than nearest neighbour: a class photo reduced to 200
    /// dots by point sampling loses whole facial features, and the dither then
    /// has nothing to work with.
    public static func resample(
        _ image: GrayscaleImage,
        to target: (width: Int, height: Int),
        preservingAspectRatio: Bool
    ) -> (samples: [Double], width: Int, height: Int) {
        var targetWidth = max(1, target.width)
        var targetHeight = max(1, target.height)

        if preservingAspectRatio {
            let scale = min(
                Double(targetWidth) / Double(image.width),
                Double(targetHeight) / Double(image.height)
            )
            targetWidth = max(1, Int((Double(image.width) * scale).rounded()))
            targetHeight = max(1, Int((Double(image.height) * scale).rounded()))
        }

        if targetWidth == image.width, targetHeight == image.height {
            return (image.samples, image.width, image.height)
        }

        var result = [Double](repeating: 1, count: targetWidth * targetHeight)
        let scaleX = Double(image.width) / Double(targetWidth)
        let scaleY = Double(image.height) / Double(targetHeight)

        for y in 0 ..< targetHeight {
            let sourceY0 = Int(Double(y) * scaleY)
            let sourceY1 = max(sourceY0 + 1, Int(Double(y + 1) * scaleY))
            for x in 0 ..< targetWidth {
                let sourceX0 = Int(Double(x) * scaleX)
                let sourceX1 = max(sourceX0 + 1, Int(Double(x + 1) * scaleX))

                var total = 0.0
                var count = 0
                for sy in sourceY0 ..< min(sourceY1, image.height) {
                    for sx in sourceX0 ..< min(sourceX1, image.width) {
                        total += image.samples[sy * image.width + sx]
                        count += 1
                    }
                }
                result[y * targetWidth + x] = count > 0 ? total / Double(count) : 1
            }
        }
        return (result, targetWidth, targetHeight)
    }

    /// Build a `CGImage` from a one-bit bitmap, for compositing.
    public static func makeImage(from bitmap: MonochromeBitmap) -> CGImage? {
        guard bitmap.width > 0, bitmap.height > 0 else { return nil }
        var pixels = [UInt8](repeating: 255, count: bitmap.width * bitmap.height)
        for index in 0 ..< pixels.count {
            pixels[index] = bitmap.pixels[index] ? 0 : 255
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.linearGray),
              let provider = CGDataProvider(data: Data(pixels) as CFData)
        else { return nil }

        return CGImage(
            width: bitmap.width,
            height: bitmap.height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: bitmap.width,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    /// Encode a bitmap as PNG, for export and for test fixtures.
    public static func pngData(from bitmap: MonochromeBitmap, scale: Int = 1) -> Data? {
        let scale = max(1, scale)
        let width = bitmap.width * scale
        let height = bitmap.height * scale
        guard width > 0, height > 0 else { return nil }

        var pixels = [UInt8](repeating: 255, count: width * height)
        for y in 0 ..< bitmap.height {
            for x in 0 ..< bitmap.width where bitmap[x, y] {
                for sy in 0 ..< scale {
                    let row = (y * scale + sy) * width
                    for sx in 0 ..< scale {
                        pixels[row + x * scale + sx] = 0
                    }
                }
            }
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.linearGray),
              let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 8,
                  bytesPerRow: width,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              )
        else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
