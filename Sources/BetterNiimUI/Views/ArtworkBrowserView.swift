import LabelKit
import NiimbotKit
import StencilKit
import SwiftUI

/// A single drawing from the catalogue, drawn as SwiftUI shapes.
///
/// Drawn directly from the parsed outline rather than rasterised, so it stays
/// crisp at any size and needs no image cache.
struct ClipartShape: Shape {
    let path: VectorPath
    var preservesAspectRatio = true

    func path(in rect: CGRect) -> Path {
        Path(path.cgPath(fitting: rect, preservingAspectRatio: preservesAspectRatio))
    }
}

/// Renders a catalogue entry the way its source set intends.
struct ClipartView: View {
    let entry: ClipartEntry
    var catalogue: ClipartCatalog = .shared

    var body: some View {
        GeometryReader { proxy in
            if let vector = catalogue.path(for: entry.id) {
                let shape = ClipartShape(path: vector)
                if entry.isStroked {
                    // A stroke-drawn icon filled in comes out as a solid blob.
                    shape.stroke(
                        .primary,
                        style: StrokeStyle(
                            lineWidth: strokeWidth(in: proxy.size),
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                } else {
                    shape.fill(.primary)
                }
            }
        }
    }

    private func strokeWidth(in size: CGSize) -> CGFloat {
        // The source's stroke width is in its own coordinate space; scale it to
        // however large the icon is being drawn.
        let box = entry.box
        guard box.width > 0 else { return 1.5 }
        let scale = min(size.width, size.height) / box.width
        return max(0.7, entry.strokeWidth * scale)
    }
}

/// Browse the whole artwork catalogue.
struct ArtworkBrowserView: View {
    @Environment(AppModel.self) private var appModel
    @State private var searchText = ""
    @State private var selectedTopic: String?
    @State private var showingLicences = false

    private let columns = [GridItem(.adaptive(minimum: 78, maximum: 110), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.Spacing.regular) {
                categoryPicker

                if results.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(results) { entry in
                            ClipartTile(entry: entry)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background(Color(.secondarySystemBackgroundCompat))
        .navigationTitle(Text("Artwork", bundle: .module))
        .searchable(text: $searchText, prompt: Text("Search artwork", bundle: .module))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingLicences = true
                } label: {
                    Label {
                        Text("Licences", bundle: .module)
                    } icon: {
                        Image(systemName: "info.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showingLicences) {
            NavigationStack { ArtworkLicencesView() }
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Button {
                    selectedTopic = nil
                } label: {
                    Text("All", bundle: .module).font(.subheadline.weight(.medium))
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)

                ForEach(appModel.clipart.topics, id: \.self) { topic in
                    Button {
                        selectedTopic = selectedTopic == topic ? nil : topic
                    } label: {
                        Text(artworkTopicName(topic)).font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .tint(selectedTopic == topic ? .accentColor : .primary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        }
        .scrollIndicators(.hidden)
    }

    private var results: [ClipartEntry] {
        if !searchText.isEmpty {
            return appModel.clipart.search(searchText, limit: 400)
        }
        if let selectedTopic {
            return Array(appModel.clipart.entries(inTopic: selectedTopic).prefix(400))
        }
        return Array(appModel.clipart.entries.prefix(400))
    }
}

/// One drawing in the grid.
private struct ClipartTile: View {
    let entry: ClipartEntry

    var body: some View {
        VStack(spacing: 6) {
            ClipartView(entry: entry)
                .padding(12)
                .frame(width: 64, height: 64)
                .background(.background, in: .rect(cornerRadius: 14))

            Text(entry.name)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .help(entry.name)
    }
}

/// Pick a drawing, for a template field or the editor.
struct ArtworkPickerView: View {
    var onSelect: (String) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    private let columns = [GridItem(.adaptive(minimum: 72, maximum: 100), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(results) { entry in
                    Button {
                        onSelect(entry.id)
                        dismiss()
                    } label: {
                        ClipartView(entry: entry)
                            .padding(10)
                            .frame(width: 58, height: 58)
                            .background(.background, in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    .help(entry.name)
                    // A drawing has no text, so without this a UI test has to
                    // guess which of the buttons on screen is one.
                    .accessibilityIdentifier("clipart.\(entry.id)")
                    .accessibilityLabel(entry.name)
                }
            }
            .padding(16)
        }
        .background(Color(.secondarySystemBackgroundCompat))
        .navigationTitle(Text("Choose artwork", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(text: $searchText, prompt: Text("Search artwork", bundle: .module))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Text("Cancel", bundle: .module) }
            }
        }
    }

    private var results: [ClipartEntry] {
        searchText.isEmpty
            ? Array(appModel.clipart.entries.prefix(300))
            : appModel.clipart.search(searchText, limit: 300)
    }
}

/// Where the artwork came from and what its licence is.
struct ArtworkLicencesView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Text(
                    """
                    The artwork in BetterNiim comes from these openly licensed \
                    collections. Their licences are listed here because using \
                    them means crediting them.
                    """,
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }

            ForEach(appModel.clipart.sets) { set in
                Section {
                    LabeledContent {
                        Text(set.licence)
                    } label: {
                        Text("Licence", bundle: .module)
                    }
                    LabeledContent {
                        Text(set.iconCount, format: .number)
                            .monospacedDigit()
                    } label: {
                        Text("Drawings", bundle: .module)
                    }
                    if let url = URL(string: set.homepage) {
                        Link(destination: url) {
                            LabeledContent {
                                Text(set.homepage)
                                    .font(.caption)
                            } label: {
                                Text("Home page", bundle: .module)
                            }
                        }
                    }
                    if let url = URL(string: set.licenceURL) {
                        Link(destination: url) {
                            Text("Read the licence", bundle: .module)
                        }
                    }
                } header: {
                    Text(set.name)
                }
            }
        }
        .navigationTitle(Text("Artwork licences", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button { dismiss() } label: { Text("Done", bundle: .module) }
            }
        }
    }
}

/// Choose a label size, from the sizes NIIMBOT sells or a custom one.
struct LabelSizePicker: View {
    @Binding var size: LabelSize
    var model: PrinterModelInfo?

    @State private var isCustom = false

    var body: some View {
        Picker(selection: presetBinding) {
            ForEach(presets) { preset in
                Text(preset.name).tag(Optional(preset.id))
            }
            Text("Custom", bundle: .module).tag(String?.none)
        } label: {
            Text("Size", bundle: .module)
        }

        if presetBinding.wrappedValue == nil {
            LabeledContent {
                HStack(spacing: 6) {
                    TextField(
                        "",
                        value: Binding(get: { size.width }, set: { size.width = max(5, $0) }),
                        format: .number.precision(.fractionLength(0 ... 1))
                    )
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                    Text(verbatim: "×")
                        .foregroundStyle(.secondary)
                    TextField(
                        "",
                        value: Binding(get: { size.height }, set: { size.height = max(5, $0) }),
                        format: .number.precision(.fractionLength(0 ... 1))
                    )
                    .frame(width: 64)
                    .multilineTextAlignment(.trailing)
                    Text(verbatim: "mm").foregroundStyle(.secondary)
                }
                .monospacedDigit()
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
            } label: {
                Text("Dimensions", bundle: .module)
            }
        }

        if let model, size.width > model.printableWidthMM + 0.05 {
            Label {
                Text(
                    "This is wider than \(model.displayName) can print (\(formattedMillimetres(model.printableWidthMM))).",
                    bundle: .module
                )
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.caption)
            .foregroundStyle(.orange)
        }
    }

    private var presets: [LabelPreset] {
        LabelPreset.presets(for: model)
    }

    private var presetBinding: Binding<String?> {
        Binding(
            get: {
                presets.first {
                    abs($0.size.width - size.width) < 0.01
                        && abs($0.size.height - size.height) < 0.01
                }?.id
            },
            set: { newValue in
                guard let newValue, let preset = presets.first(where: { $0.id == newValue })
                else { return }
                size = preset.size
            }
        )
    }
}


/// What to call an artwork topic, in the reader's language.
///
/// The topics themselves are stable keys assigned by Tools/cliparttopics; only
/// the names shown here are translated.
func artworkTopicName(_ topic: String) -> String {
    switch topic {
    case "animals": String(localized: "Animals", bundle: .module)
    case "food": String(localized: "Food and drink", bundle: .module)
    case "school": String(localized: "School", bundle: .module)
    case "nature": String(localized: "Nature and weather", bundle: .module)
    case "people": String(localized: "People", bundle: .module)
    case "sport": String(localized: "Sport and play", bundle: .module)
    case "science": String(localized: "Science and maths", bundle: .module)
    case "art": String(localized: "Music and art", bundle: .module)
    case "travel": String(localized: "Travel", bundle: .module)
    case "buildings": String(localized: "Buildings", bundle: .module)
    case "health": String(localized: "Health and safety", bundle: .module)
    case "technology": String(localized: "Technology", bundle: .module)
    case "time": String(localized: "Time", bundle: .module)
    case "symbols": String(localized: "Symbols and arrows", bundle: .module)
    case "shapes": String(localized: "Shapes", bundle: .module)
    case "text": String(localized: "Text", bundle: .module)
    default: String(localized: "Everything else", bundle: .module)
    }
}
