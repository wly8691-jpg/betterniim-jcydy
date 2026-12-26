import LabelKit
import SwiftUI

/// The border library.
///
/// Borders sit alongside the clip art because that is where someone looks for
/// something decorative to put on a label, but they are not clip art: a drawing
/// is scaled into whatever box it is given, and a border has to be *redrawn*
/// for its box. A scalloped edge stretched from a 75 mm badge onto a 12 mm tape
/// stops being round, and bunting stretched along a long label stops being
/// triangles. So each of these is geometry evaluated at the label's real size,
/// and the previews here are the same code running at preview size.
struct BorderPickerView: View {
    var onSelect: (BorderKind) -> Void

    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 132, maximum: 200), spacing: 14)]

    private func kinds(in family: BorderKind.Family) -> [BorderKind] {
        BorderKind.allCases.filter { $0.family == family }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
                ForEach(BorderKind.Family.allCases, id: \.self) { family in
                    Section {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(kinds(in: family), id: \.self) { kind in
                                Button {
                                    onSelect(kind)
                                    dismiss()
                                } label: {
                                    VStack(spacing: 6) {
                                        BorderPreview(kind: kind)
                                            .frame(height: 58)
                                            .frame(maxWidth: .infinity)
                                            .background(.background, in: .rect(cornerRadius: 12))
                                        Text(borderName(kind))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                                .help(borderName(kind))
                                // The cell holds a drawing and a caption, so
                                // its composed label is not the border's name.
                                .accessibilityIdentifier("border.\(kind.rawValue)")
                                .accessibilityLabel(borderName(kind))
                            }
                        }
                        .padding(.horizontal, 16)
                    } header: {
                        Text(borderFamilyName(family))
                            .font(.headline)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.bar)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .background(Color(.secondarySystemBackgroundCompat))
        .navigationTitle(Text("Borders", bundle: .module))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Cancel", bundle: .module) }
                }
            }
    }
}

/// One border, drawn by the renderer that will print it.
///
/// Not an illustration of the border: the same `BorderRenderer` call the label
/// makes, so what is offered and what prints cannot disagree.
private struct BorderPreview: View {
    let kind: BorderKind

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                // A label-ish aspect at a plausible physical size, so the
                // motifs are the size they would really be.
                let millimetres = CGSize(width: 40, height: 18)
                let scale = min(size.width / millimetres.width, size.height / millimetres.height)
                cg.translateBy(
                    x: (size.width - millimetres.width * scale) / 2,
                    y: (size.height - millimetres.height * scale) / 2
                )
                cg.scaleBy(x: scale, y: scale)
                BorderRenderer.draw(
                    BorderContent(kind: kind, lineWidth: 0.4, inset: 1),
                    in: CGRect(origin: .zero, size: millimetres),
                    context: cg
                )
            }
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(borderName(kind))
    }
}
