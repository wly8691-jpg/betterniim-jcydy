import LabelKit
import SwiftUI

/// Choosing a typeface by reading its name is choosing blind.
///
/// The whole reason BetterNiim ships twelve faces is that the differences
/// matter to a teacher — Andika's single-storey `a` because that is how the
/// class is taught to write it, OpenDyslexic's weighted feet, Bebas Neue's
/// condensed caps for a long word on narrow tape. A list of names hides
/// exactly the thing being chosen, so every row is set in its own face.
struct FontPickerLink: View {
    /// The chosen font, or nil for "whatever the label uses".
    @Binding var selection: String?
    /// Title of the row that pushes the list.
    var title: LocalizedStringKey
    /// Whether the list offers "Label default" as an option.
    var offersLabelDefault: Bool

    var body: some View {
        NavigationLink {
            FontList(selection: $selection, offersLabelDefault: offersLabelDefault)
        } label: {
            LabeledContent {
                if let font = FontCatalog.entry(for: selection) {
                    Text(font.displayName)
                        .font(.specimen(font, size: 15))
                        .foregroundStyle(.secondary)
                } else {
                    Text("Label default", bundle: .module).foregroundStyle(.secondary)
                }
            } label: {
                Text(title, bundle: .module)
            }
        }
    }
}

/// The specimen list itself.
private struct FontList: View {
    @Binding var selection: String?
    var offersLabelDefault: Bool

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if offersLabelDefault {
                Section {
                    row(nil, name: Text("Label default", bundle: .module), specimen: nil)
                }
            }

            ForEach(FontCatalog.byCategory(), id: \.0) { category, fonts in
                Section {
                    ForEach(fonts) { font in
                        row(
                            font.id,
                            name: Text(font.displayName),
                            specimen: font
                        )
                    }
                } header: {
                    Text(fontCategoryName(category))
                }
            }
        }
        .navigationTitle(Text("Font", bundle: .module))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func row(_ id: String?, name: Text, specimen: LabelFont?) -> some View {
        Button {
            selection = id
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    name
                        .font(specimen.map { .specimen($0, size: 19) } ?? .body)
                        .foregroundStyle(.primary)
                    if let note = specimen?.note {
                        Text(note)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
                if selection == id {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == id ? [.isSelected] : [])
    }
}

/// What to call a font category in a picker.
///
/// Lives here rather than in LabelKit so it is translated alongside the rest of
/// the interface: LabelKit ships no string catalogue of its own.
func fontCategoryName(_ category: LabelFont.Category) -> String {
    switch category {
    case .classroom: String(localized: "Classroom", bundle: .module)
    case .accessible: String(localized: "Easier to read", bundle: .module)
    case .sansSerif: String(localized: "Sans serif", bundle: .module)
    case .serif: String(localized: "Serif", bundle: .module)
    case .display: String(localized: "Display", bundle: .module)
    case .monospace: String(localized: "Fixed width", bundle: .module)
    case .handwriting: String(localized: "Handwriting", bundle: .module)
    }
}

extension Font {
    /// A font set in the face it names.
    ///
    /// The system entry has no PostScript name to ask for, and a bundled file
    /// that failed to register would silently fall back anyway, so both end up
    /// on the system face by the same route.
    static func specimen(_ font: LabelFont, size: CGFloat) -> Font {
        FontCatalog.ensureRegistered()
        guard !font.postScriptName.isEmpty else { return .system(size: size) }
        return .custom(font.postScriptName, size: size)
    }
}
