import CoreGraphics
import LabelKit
import SwiftUI

/// Renders a design and shows it as a physical label.
///
/// Rendering happens off the main actor and is keyed on the document, so a
/// scrolling grid does not re-render the same design on every frame. The label
/// is presented as an object lying on a surface rather than as a picture in a
/// frame, because judging a label is mostly about judging its proportions.
struct LabelPreview: View {
    let document: LabelDocument
    /// Draw margin and overflow guides. Off for library thumbnails.
    var showsGuides: Bool = false
    var maximumHeight: CGFloat = 260

    @State private var image: CGImage?
    @State private var renderedFingerprint: Int?

    var body: some View {
        GeometryReader { proxy in
            let size = document.renderedSize
            let aspect = size.height > 0 ? size.width / size.height : 1
            let width = min(proxy.size.width, proxy.size.height * aspect)
            let height = width / max(aspect, 0.0001)

            ZStack {
                if let image {
                    Image(decorative: image, scale: 1, orientation: .up)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                } else {
                    // Paper, not a spinner: the label is white before it has
                    // anything on it, so an empty preview is honest.
                    Color.clear
                }
            }
            .frame(width: max(width, 1), height: max(height, 1))
            .labelPresentation(
                cornerRadius: Design.labelCornerRadius(
                    forWidthInPoints: width, millimetres: size.width
                )
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxHeight: maximumHeight)
        .task(id: fingerprint) { await render() }
    }

    /// Cheap identity for the rendered output.
    private var fingerprint: Int {
        var hasher = Hasher()
        hasher.combine(document)
        hasher.combine(showsGuides)
        return hasher.finalize()
    }

    private func render() async {
        let target = fingerprint
        guard renderedFingerprint != target else { return }

        let document = document
        let showsGuides = showsGuides
        let rendered = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            let scale = min(
                12,
                max(4, 900 / max(document.renderedSize.width, 1))
            )
            return try? LabelRenderer.renderPreviewImage(
                document,
                options: RenderOptions(
                    symbolProvider: StencilProvider.shared, showsGuides: showsGuides
                ),
                scale: scale
            )
        }.value

        guard !Task.isCancelled else { return }
        image = rendered
        renderedFingerprint = target
    }
}

/// A compact label preview for a grid cell, with its size beneath.
struct LabelCard: View {
    let document: LabelDocument
    var title: String?
    var subtitle: String?
    var badge: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.tight) {
            LabelPreview(document: document, maximumHeight: 96)
                .frame(height: 96)
                .padding(10)
                .frame(maxWidth: .infinity)
                .background(Design.canvasBackground, in: .rect(cornerRadius: 18))

            if let title {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }

            HStack(spacing: 6) {
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.tint.opacity(0.15), in: .capsule)
                        .foregroundStyle(.tint)
                }
            }
        }
        .contentShape(.rect)
    }
}

/// The dimensions of a label, set in the monospaced face used for all measurements.
struct MeasurementText: View {
    let size: LabelSize

    var body: some View {
        Text(
            "\(size.width.formatted(.number.precision(.fractionLength(0 ... 1)))) × "
                + "\(size.height.formatted(.number.precision(.fractionLength(0 ... 1)))) mm"
        )
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
    }
}
