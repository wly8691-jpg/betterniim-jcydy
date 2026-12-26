import LabelKit
import StencilKit
import SwiftUI

/// The stencil library: ready-made designs, grouped by what they are for.
struct TemplateBrowserView: View {
    var onUse: (EditorRequest) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(PrinterController.self) private var printer

    @State private var searchText = ""
    @State private var selectedCategory: TemplateCategory?
    @State private var configuring: LabelTemplate?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.Spacing.loose) {
                categoryPicker

                if results.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .padding(.top, 60)
                } else {
                    LazyVGrid(columns: columns, spacing: 22) {
                        ForEach(results) { template in
                            Button {
                                configuring = template
                            } label: {
                                LabelCard(
                                    document: template.makePreview(),
                                    title: template.name,
                                    subtitle: template.summary
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background(Color(.secondarySystemBackgroundCompat))
        .navigationTitle(Text("Templates", bundle: .module))
        .searchable(text: $searchText, prompt: Text("Search templates", bundle: .module))
        .sheet(item: $configuring) { template in
            NavigationStack {
                TemplateSetupView(template: template) { document in
                    configuring = nil
                    onUse(EditorRequest(document: document))
                }
            }
            .presentationDetents([.large])
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                CategoryChip(
                    title: String(localized: "All", bundle: .module),
                    symbol: "square.grid.2x2",
                    isSelected: selectedCategory == nil
                ) {
                    selectedCategory = nil
                }

                ForEach(appModel.templates.populatedCategories) { category in
                    CategoryChip(
                        title: category.englishName,
                        symbol: category.symbolName,
                        isSelected: selectedCategory == category
                    ) {
                        selectedCategory = selectedCategory == category ? nil : category
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        }
        .scrollIndicators(.hidden)
    }

    private var results: [LabelTemplate] {
        let matching = searchText.isEmpty
            ? appModel.templates.templates
            : appModel.templates.search(searchText)

        let inCategory = selectedCategory.map { category in
            matching.filter { $0.category == category }
        } ?? matching

        // With a printer connected, order by how well each design suits the
        // stock actually loaded — a wide design first for a wide roll.
        if let size = printer.model.map({ model in
            LabelSize(
                width: min(appModel.defaultLabelSize.width, model.printableWidthMM),
                height: appModel.defaultLabelSize.height
            )
        }) {
            let ordered = appModel.templates.templates(fitting: size)
            let rank = Dictionary(
                uniqueKeysWithValues: ordered.enumerated().map { ($0.element.id, $0.offset) }
            )
            return inCategory.sorted { (rank[$0.id] ?? .max) < (rank[$1.id] ?? .max) }
        }
        return inCategory
    }
}

/// A pill that filters the template grid.
private struct CategoryChip: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .labelStyle(.titleAndIcon)
        }
        .buttonStyle(isSelected ? AnyPrimitiveButtonStyle(.glassProminent) : AnyPrimitiveButtonStyle(.glass))
        .buttonBorderShape(.capsule)
    }
}

/// Erases the two glass button styles so a chip can switch between them.
private struct AnyPrimitiveButtonStyle: PrimitiveButtonStyle {
    private let make: (Configuration) -> AnyView

    init<S: PrimitiveButtonStyle>(_ style: S) {
        make = { configuration in AnyView(style.makeBody(configuration: configuration)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        make(configuration)
    }
}

/// Fill in a template's fields and see the result before using it.
struct TemplateSetupView: View {
    let template: LabelTemplate
    var onCreate: (LabelDocument) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(PrinterController.self) private var printer
    @Environment(\.dismiss) private var dismiss

    @State private var values: [String: String] = [:]
    @State private var size: LabelSize
    @State private var showingIconPicker: String?

    init(template: LabelTemplate, onCreate: @escaping (LabelDocument) -> Void) {
        self.template = template
        self.onCreate = onCreate
        _size = State(initialValue: template.preferredSize)
    }

    var body: some View {
        Form {
            Section {
                LabelPreview(document: document, maximumHeight: 180)
                    .frame(height: 180)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
            } footer: {
                Text(verbatim: template.summary)
            }

            Section {
                ForEach(template.fields) { field in
                    fieldRow(field)
                }
            } header: {
                Text("Details", bundle: .module)
            }

            Section {
                LabelSizePicker(size: $size, model: printer.model)
            } header: {
                Text("Label size", bundle: .module)
            } footer: {
                if !template.fits(size) {
                    Label {
                        Text("This design needs a bigger label to stay readable.", bundle: .module)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(template.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    dismiss()
                } label: {
                    Text("Cancel", bundle: .module)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    onCreate(document)
                } label: {
                    Text("Use template", bundle: .module)
                }
                .buttonStyle(.glassProminent)
            }
        }
        .sheet(item: Binding(
            get: { showingIconPicker.map { IdentifiedString(value: $0) } },
            set: { showingIconPicker = $0?.value }
        )) { field in
            NavigationStack {
                ArtworkPickerView { identifier in
                    values[field.value] = identifier
                    showingIconPicker = nil
                }
            }
        }
        .onAppear(perform: seedDefaults)
    }

    @ViewBuilder
    private func fieldRow(_ field: TemplateField) -> some View {
        switch field.kind {
        case .choice(let options):
            Picker(field.label, selection: binding(for: field)) {
                ForEach(options, id: \.self) { option in
                    Text(option).tag(option)
                }
            }
        case .multilineText:
            VStack(alignment: .leading, spacing: 4) {
                Text(field.label).font(.caption).foregroundStyle(.secondary)
                TextEditor(text: binding(for: field))
                    .frame(minHeight: 80)
                    .font(.body)
            }
        case .number:
            TextField(field.label, text: binding(for: field), prompt: Text(field.placeholder))
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
        default:
            if field.id == "icon" {
                Button {
                    showingIconPicker = field.id
                } label: {
                    HStack {
                        Text(field.label)
                        Spacer()
                        Text(
                            values[field.id].flatMap { appModel.clipart.entry(for: $0)?.name }
                                ?? String(localized: "Choose", bundle: .module)
                        )
                        .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            } else {
                TextField(field.label, text: binding(for: field), prompt: Text(field.placeholder))
            }
        }
    }

    private func binding(for field: TemplateField) -> Binding<String> {
        Binding(
            get: { values[field.id] ?? "" },
            set: { values[field.id] = $0 }
        )
    }

    private var document: LabelDocument {
        var built = template.makeDocument(
            TemplateContext(
                size: size,
                values: values,
                labelType: printer.labelType,
                fontIdentifier: appModel.defaultFontIdentifier
            )
        )
        // Anything still blank shows its example text in the preview, so the
        // user is judging a finished label rather than an empty frame.
        if built.elements.allSatisfy({ $0.allMarkers.isEmpty }) { return built }
        var examples: [String: String] = [:]
        for field in template.fields where (values[field.id] ?? "").isEmpty {
            examples[field.id] = field.placeholder
        }
        built.elements = built.elements.map { $0.resolving(examples) }
        return built
    }

    private func seedDefaults() {
        guard values.isEmpty else { return }
        for field in template.fields where !field.defaultValue.isEmpty {
            values[field.id] = field.defaultValue
        }
        if let preferred = printer.model.map({ model in
            LabelSize(
                width: min(template.preferredSize.width, model.printableWidthMM),
                height: template.preferredSize.height
            )
        }) {
            size = preferred
        }
    }
}

/// A `String` that can drive an `item:` sheet.
struct IdentifiedString: Identifiable {
    var value: String
    var id: String { value }
}
