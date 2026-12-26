import LabelKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The user's saved designs.
struct LibraryView: View {
    var onEdit: (EditorRequest) -> Void

    @Environment(AppModel.self) private var appModel
    @Environment(PrinterController.self) private var printer
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedLabel.modifiedAt, order: .reverse) private var labels: [SavedLabel]

    @State private var searchText = ""
    @State private var showingFavouritesOnly = false
    @State private var confirmingDeletion: SavedLabel?
    @State private var showingImport = false
    @State private var importFailure: String?

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 14)]

    var body: some View {
        Group {
            if labels.isEmpty {
                emptyState
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                grid
            }
        }
        .navigationTitle(Text("My labels", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
        .searchable(text: $searchText, prompt: Text("Search your labels", bundle: .module))
        .fileImporter(isPresented: $showingImport, allowedContentTypes: [.json]) { result in
            importJcydy(result)
        }
        .alert("Import failed", isPresented: Binding(
            get: { importFailure != nil },
            set: { if !$0 { importFailure = nil } }
        )) {
            Button("OK", role: .cancel) { importFailure = nil }
        } message: {
            Text(importFailure ?? "")
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    onEdit(EditorRequest(document: appModel.makeBlankDocument(
                        detected: printer.detectedLabelSize ?? printer.defaultStockSize,
                        printableWidthMM: printer.printableWidthMM
                    )))
                } label: {
                    Label {
                        Text("New label", bundle: .module)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .keyboardShortcut("n")
            }

            ToolbarItem {
                Button {
                    showingImport = true
                } label: {
                    Label("Import JCYDY template", systemImage: "square.and.arrow.down")
                }
            }

            if !labels.isEmpty {
                ToolbarItem {
                    Toggle(isOn: $showingFavouritesOnly) {
                        Label {
                            Text("Favourites", bundle: .module)
                        } icon: {
                            Image(systemName: showingFavouritesOnly ? "star.fill" : "star")
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            Text("Delete this label?", bundle: .module),
            isPresented: Binding(
                get: { confirmingDeletion != nil },
                set: { if !$0 { confirmingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                if let label = confirmingDeletion { delete(label) }
                confirmingDeletion = nil
            } label: {
                Text("Delete", bundle: .module)
            }
            Button(role: .cancel) { confirmingDeletion = nil } label: {
                Text("Keep", bundle: .module)
            }
        } message: {
            Text("This cannot be undone.", bundle: .module)
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 22) {
                ForEach(filtered) { label in
                    if let document = label.document {
                        Button {
                            onEdit(EditorRequest(document: document, savedLabelID: label.id))
                        } label: {
                            LabelCard(
                                document: document,
                                title: label.name.isEmpty
                                    ? String(localized: "Untitled label", bundle: .module)
                                    : label.name,
                                subtitle: label.modifiedAt.formatted(
                                    .relative(presentation: .named)
                                ),
                                badge: label.printCount > 0
                                    ? String(
                                        localized: "\(label.printCount) printed", bundle: .module
                                    )
                                    : nil
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu { menu(for: label, document: document) }
                    } else {
                        UnreadableLabelCard(name: label.name) { delete(label) }
                    }
                }
            }
            .padding(20)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background(Color(.secondarySystemBackgroundCompat))
    }

    @ViewBuilder
    private func menu(for label: SavedLabel, document: LabelDocument) -> some View {
        Button {
            label.isFavourite.toggle()
        } label: {
            Label {
                Text(label.isFavourite ? "Remove from favourites" : "Add to favourites", bundle: .module)
            } icon: {
                Image(systemName: label.isFavourite ? "star.slash" : "star")
            }
        }

        Button {
            let copy = document.duplicated(
                named: String(localized: "\(label.name) copy", bundle: .module)
            )
            context.insert(SavedLabel(document: copy))
        } label: {
            Label {
                Text("Duplicate", bundle: .module)
            } icon: {
                Image(systemName: "plus.square.on.square")
            }
        }

        ShareLink(
            item: LabelDocumentFile(document: document),
            preview: SharePreview(label.name)
        ) {
            Label {
                Text("Share", bundle: .module)
            } icon: {
                Image(systemName: "square.and.arrow.up")
            }
        }

        Divider()

        Button(role: .destructive) {
            confirmingDeletion = label
        } label: {
            Label {
                Text("Delete", bundle: .module)
            } icon: {
                Image(systemName: "trash")
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label {
                Text("No labels yet", bundle: .module)
            } icon: {
                Image(systemName: "square.stack")
            }
        } description: {
            Text("Start from a template, or design one from scratch.", bundle: .module)
        } actions: {
            Button {
                onEdit(EditorRequest(document: appModel.makeBlankDocument(
                        detected: printer.detectedLabelSize ?? printer.defaultStockSize,
                        printableWidthMM: printer.printableWidthMM
                    )))
            } label: {
                Text("New label", bundle: .module)
            }
            .buttonStyle(.glassProminent)
        }
    }

    private var filtered: [SavedLabel] {
        var results = labels
        if showingFavouritesOnly { results = results.filter(\.isFavourite) }
        guard !searchText.isEmpty else { return results }

        let query = searchText.lowercased()
        return results.filter { label in
            label.name.lowercased().contains(query)
                || label.tags.contains { $0.lowercased().contains(query) }
        }
    }

    /// 导入一个精臣云打印模板 JSON（`JcydyTemplateImporter` 的字段映射）。
    private func importJcydy(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            importFailure = error.localizedDescription
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let document = try JcydyTemplateImporter.decode(data)
                context.insert(SavedLabel(document: document))
            } catch {
                importFailure = error.localizedDescription
            }
        }
    }

    private func delete(_ label: SavedLabel) {
        context.delete(label)
    }
}

/// A row for a design whose stored document cannot be read.
///
/// Shown rather than hidden: silently dropping a design the user made is worse
/// than telling them it is broken and letting them clear it out.
private struct UnreadableLabelCard: View {
    let name: String
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.tight) {
            ZStack {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
            }
            .frame(height: 130)
            .frame(maxWidth: .infinity)
            .background(Design.canvasBackground, in: .rect(cornerRadius: 18))

            Text(name.isEmpty ? String(localized: "Untitled label", bundle: .module) : name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            Text("This label could not be opened.", bundle: .module)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .contextMenu {
            Button(role: .destructive, action: onDelete) {
                Label {
                    Text("Delete", bundle: .module)
                } icon: {
                    Image(systemName: "trash")
                }
            }
        }
    }
}
