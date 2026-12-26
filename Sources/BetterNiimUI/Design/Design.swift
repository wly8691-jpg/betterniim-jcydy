import SwiftUI

/// Shared metrics and small view treatments.
///
/// Deliberately thin. The app is built on the platform's own material
/// language — Liquid Glass, system materials, semantic colours, Dynamic Type —
/// so almost nothing here overrides the system. What is defined is the handful
/// of things the system has no opinion about: how a physical label is presented
/// on screen, and the spacing rhythm the editor uses.
public enum Design {
    /// Corner radius that reads as a die-cut label rather than a card.
    ///
    /// Real label stock is cut with a radius of about 2 mm, so the radius is
    /// derived from the label's own size rather than fixed in points — a 12 mm
    /// tape and a 54 mm badge should look equally like themselves.
    public static func labelCornerRadius(forWidthInPoints width: Double, millimetres: Double) -> Double {
        guard millimetres > 0 else { return 4 }
        let pointsPerMM = width / millimetres
        return min(max(2 * pointsPerMM, 3), 14)
    }

    /// Spacing rhythm used across panels and inspectors.
    public enum Spacing {
        public static let hairline: CGFloat = 1
        public static let tight: CGFloat = 6
        public static let regular: CGFloat = 12
        public static let loose: CGFloat = 20
        public static let section: CGFloat = 28
    }

    /// The tint used for canvas guides — margins, alignment, the print-head limit.
    ///
    /// Separate from the app's accent so a guide never reads as something the
    /// user can tap.
    public static let guideTint = Color.accentColor.opacity(0.7)

    /// The colour of the surface a label is shown resting on.
    public static let canvasBackground = Color(white: 0.5).opacity(0.12)
}

extension View {
    /// Present a view as a physical label: paper white, die-cut, with a shadow
    /// that suggests it is lying on the surface rather than floating above it.
    func labelPresentation(cornerRadius: Double) -> some View {
        background(.white)
            .clipShape(.rect(cornerRadius: cornerRadius))
            .overlay {
                // A hairline in the separator colour reads as the die cut, and
                // keeps a white label visible against a light background.
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)
            }
            .shadow(color: .black.opacity(0.16), radius: 8, x: 0, y: 3)
    }

    /// Apply a glass treatment only where the platform draws one.
    ///
    /// Keeps call sites free of availability noise while leaving one place to
    /// change if the treatment needs tuning.
    func panelGlass(in shape: some Shape = .rect(cornerRadius: 16)) -> some View {
        glassEffect(.regular, in: shape)
    }
}

/// A number formatted for a measurement field.
///
/// Millimetres are shown to one decimal place with a unit, because a label
/// bought as "50 × 30" should read as `50.0 mm` and not as `50.00000001`.
public func formattedMillimetres(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0 ... 1))) + " mm"
}
