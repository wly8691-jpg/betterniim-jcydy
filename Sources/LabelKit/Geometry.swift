import Foundation

// Everything in a label document is measured in millimetres.
//
// Not points, not dots. A design made for a 203 dpi B1 has to print identically
// on a 300 dpi B1 Pro, and a teacher measuring a label with a ruler should get
// the number they typed. Dots exist only inside the renderer, at the last step.

/// A size in millimetres.
public struct LabelSize: Codable, Hashable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    public static let zero = LabelSize(width: 0, height: 0)

    public var area: Double { width * height }
    public var aspectRatio: Double { height == 0 ? 0 : width / height }

    /// This size with width and height exchanged.
    public var transposed: LabelSize { LabelSize(width: height, height: width) }
}

/// A point in millimetres, origin top-left.
public struct LabelPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = LabelPoint(x: 0, y: 0)
}

/// A rectangle in millimetres, origin top-left.
public struct LabelRect: Codable, Hashable, Sendable {
    public var origin: LabelPoint
    public var size: LabelSize

    public init(origin: LabelPoint, size: LabelSize) {
        self.origin = origin
        self.size = size
    }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.init(origin: LabelPoint(x: x, y: y), size: LabelSize(width: width, height: height))
    }

    public var x: Double { origin.x }
    public var y: Double { origin.y }
    public var width: Double { size.width }
    public var height: Double { size.height }
    public var maxX: Double { origin.x + size.width }
    public var maxY: Double { origin.y + size.height }
    public var midX: Double { origin.x + size.width / 2 }
    public var midY: Double { origin.y + size.height / 2 }
    public var center: LabelPoint { LabelPoint(x: midX, y: midY) }

    public static let zero = LabelRect(x: 0, y: 0, width: 0, height: 0)

    public func inset(by amount: Double) -> LabelRect {
        LabelRect(
            x: x + amount,
            y: y + amount,
            width: max(0, width - amount * 2),
            height: max(0, height - amount * 2)
        )
    }

    public func inset(top: Double, left: Double, bottom: Double, right: Double) -> LabelRect {
        LabelRect(
            x: x + left,
            y: y + top,
            width: max(0, width - left - right),
            height: max(0, height - top - bottom)
        )
    }

    public func contains(_ point: LabelPoint) -> Bool {
        point.x >= x && point.x <= maxX && point.y >= y && point.y <= maxY
    }

    public func intersects(_ other: LabelRect) -> Bool {
        x < other.maxX && maxX > other.x && y < other.maxY && maxY > other.y
    }

    /// The smallest rectangle containing both.
    public func union(_ other: LabelRect) -> LabelRect {
        let minX = Swift.min(x, other.x)
        let minY = Swift.min(y, other.y)
        return LabelRect(
            x: minX,
            y: minY,
            width: Swift.max(maxX, other.maxX) - minX,
            height: Swift.max(maxY, other.maxY) - minY
        )
    }

    /// Whether this rectangle lies entirely inside `bounds`.
    ///
    /// A tolerance absorbs the rounding that a millimetre-to-dot conversion
    /// introduces, so a design sized exactly to the label is not flagged as
    /// overflowing by a hundredth of a millimetre.
    public func isContained(in bounds: LabelRect, tolerance: Double = 0.01) -> Bool {
        x >= bounds.x - tolerance
            && y >= bounds.y - tolerance
            && maxX <= bounds.maxX + tolerance
            && maxY <= bounds.maxY + tolerance
    }
}

/// Millimetre-to-dot conversion at a given resolution.
public struct Resolution: Hashable, Sendable {
    public let dpi: Int

    public init(dpi: Int) {
        self.dpi = max(1, dpi)
    }

    public static let dpi203 = Resolution(dpi: 203)
    public static let dpi300 = Resolution(dpi: 300)

    /// Dots per millimetre.
    public var dotsPerMM: Double { Double(dpi) / 25.4 }

    public func dots(_ millimetres: Double) -> Double { millimetres * dotsPerMM }

    /// Dots, rounded to the nearest whole dot.
    public func wholeDots(_ millimetres: Double) -> Int {
        Int((millimetres * dotsPerMM).rounded())
    }

    public func millimetres(_ dots: Double) -> Double { dots / dotsPerMM }
}

/// Horizontal placement of text within its frame.
public enum HorizontalAlignment: String, Codable, Hashable, Sendable, CaseIterable {
    case leading, center, trailing, justified
}

/// Vertical placement of text within its frame.
public enum VerticalAlignment: String, Codable, Hashable, Sendable, CaseIterable {
    case top, middle, bottom
}

/// A quarter-turn rotation applied to a whole label.
public enum LabelOrientation: Int, Codable, Hashable, Sendable, CaseIterable {
    case portrait = 0
    case landscape = 90
    case portraitUpsideDown = 180
    case landscapeReversed = 270

    /// Degrees clockwise.
    public var degrees: Double { Double(rawValue) }

    /// Whether this orientation exchanges width and height.
    public var swapsAxes: Bool { self == .landscape || self == .landscapeReversed }

    public var next: LabelOrientation {
        switch self {
        case .portrait: .landscape
        case .landscape: .portraitUpsideDown
        case .portraitUpsideDown: .landscapeReversed
        case .landscapeReversed: .portrait
        }
    }
}
