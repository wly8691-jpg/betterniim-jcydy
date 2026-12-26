import LabelKit
import NiimbotKit
import SwiftData
import SwiftUI

/// Choose how to print, then watch it print.
struct PrintSheet: View {
    let document: LabelDocument
    var onPrinted: (Int) -> Void = { _ in }

    @Environment(PrinterController.self) private var printer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    @State private var copies = 1
    @State private var previewIndex = 0

    var body: some View {
        NavigationStack {
            Group {
                if case let .printing(progress) = printer.state {
                    printingView(progress)
                } else if printer.state.isConnected {
                    settingsForm
                } else {
                    notConnected
                }
            }
            .navigationTitle(Text("Print", bundle: .module))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Close", bundle: .module) }
                }
            }
            // RootView presents the same alert, but an alert raised by a view
            // underneath a sheet never appears while the sheet is up -- which
            // is what made a failing Print button look like a dead one.
            .alert(item: Binding(
                get: { printer.alert },
                set: { printer.alert = $0 }
            )) { alert in
                Alert(title: Text(alert.title), message: Text(alert.message))
            }
        }
    }

    /// Why Print is unavailable, if it is. Nil means it will work.
    private var printProblem: PrinterAlert? {
        printer.problem(printing: document)
    }

    // MARK: - Settings

    private var settingsForm: some View {
        @Bindable var printer = printer

        return Form {
            Section {
                VStack(spacing: 10) {
                    LabelPreview(document: previewDocument, maximumHeight: 150)
                        .frame(height: 150)

                    if pages.count > 1 {
                        Stepper(value: $previewIndex, in: 0 ... (pages.count - 1)) {
                            Text(
                                "Label \(previewIndex + 1) of \(pages.count)",
                                bundle: .module
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }

            if !unresolvedMarkers.isEmpty {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("This label still has blanks on it", bundle: .module)
                                .font(.headline)
                            Text(
                                """
                                \(unresolvedMarkers.map { "{{\($0)}}" }.sorted().joined(separator: ", ")) \
                                would print exactly like that. Fill the field in, or \
                                paste a list under Print a list.
                                """,
                                bundle: .module
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }

            if let alert = printProblem, unresolvedMarkers.isEmpty {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(alert.title).font(.headline)
                            Text(alert.message).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }

            Section {
                Stepper(value: $copies, in: 1 ... 99) {
                    LabeledContent {
                        Text(copies, format: .number).monospacedDigit()
                    } label: {
                        Text("Copies of each", bundle: .module)
                    }
                }

                LabeledContent {
                    Text(totalLabels, format: .number).monospacedDigit().foregroundStyle(.secondary)
                } label: {
                    Text("Labels to print", bundle: .module)
                }
            } header: {
                Text("How many", bundle: .module)
            } footer: {
                if let roll = printer.rollInfo, let remaining = roll.remainingLabels,
                   totalLabels > remaining
                {
                    Text(
                        "The roll has \(remaining) labels left, which is fewer than this needs.",
                        bundle: .module
                    )
                    .foregroundStyle(.orange)
                }
            }

            Section {
                if let model = printer.model {
                    Picker(selection: $printer.density) {
                        ForEach(model.densityMin ... model.densityMax, id: \.self) { level in
                            Text(densityName(level, model: model)).tag(level)
                        }
                    } label: {
                        Text("Darkness", bundle: .module)
                    }

                    Picker(selection: $printer.labelType) {
                        ForEach(model.paperTypes, id: \.self) { type in
                            Text(LabelTypeName.of(type)).tag(type)
                        }
                    } label: {
                        Text("Label type", bundle: .module)
                    }
                }
            } header: {
                Text("Settings", bundle: .module)
            } footer: {
                Text(
                    """
                    Darker printing lasts longer but drains the battery and heats \
                    the head. The label type must match the roll or labels come \
                    out misaligned.
                    """,
                    bundle: .module
                )
            }

            Section {
                Button {
                    Task {
                        await printer.print(document: document, copies: copies)
                        onPrinted(totalLabels)
                    }
                } label: {
                    Text("Print \(totalLabels) labels", bundle: .module)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(printProblem != nil)
            }
            .listRowBackground(Color.clear)
        }
        .formStyle(.grouped)
    }

    // MARK: - Printing

    private func printingView(_ progress: PrintRunProgress) -> some View {
        VStack(spacing: Design.Spacing.section) {
            Spacer()

            // The preview "feeds" as the printer works: the part already printed
            // is shown, the rest dimmed, tracking the printer's own progress.
            ZStack(alignment: .top) {
                LabelPreview(document: previewDocument, maximumHeight: 190)
                    .frame(height: 190)
                    .opacity(0.35)

                LabelPreview(document: previewDocument, maximumHeight: 190)
                    .frame(height: 190)
                    .mask(alignment: .top) {
                        GeometryReader { proxy in
                            Rectangle()
                                .frame(
                                    height: proxy.size.height
                                        * CGFloat(progress.printProgress) / 100
                                )
                        }
                    }
            }
            .animation(.easeInOut(duration: 0.25), value: progress.printProgress)

            VStack(spacing: 10) {
                ProgressView(value: progress.fraction)
                    .progressViewStyle(.linear)
                    .frame(maxWidth: 320)

                Text(
                    "Label \(max(1, progress.page)) of \(max(1, progress.totalPages))",
                    bundle: .module
                )
                .font(.headline)
                .monospacedDigit()

                Text("Keep the printer nearby and switched on.", bundle: .module)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(role: .destructive) {
                Task { await printer.cancelPrint() }
            } label: {
                Text("Stop printing", bundle: .module)
                    .frame(maxWidth: 320)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Connecting, without leaving the print sheet.
    ///
    /// This used to be a dead end: a "Find a printer" button that started a
    /// scan whose results were never drawn, so the button did nothing you could
    /// see. Printers the user has connected to before come first, because
    /// almost every print is to the same machine as the last one.
    private var notConnected: some View {
        List {
            if !knownPrinters.isEmpty {
                Section {
                    ForEach(knownPrinters) { known in
                        Button {
                            Task { await printer.connect(to: known.identifier, named: known.name) }
                        } label: {
                            PrinterRow(
                                name: known.name,
                                detail: known.modelKey,
                                symbol: "printer.fill"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Your printers", bundle: .module)
                }
            }

            Section {
                if printer.discovered.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Looking for printers", bundle: .module)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(printer.discovered) { found in
                        Button {
                            Task { await printer.connect(to: found.id.uuidString, named: found.name) }
                        } label: {
                            PrinterRow(
                                name: found.name,
                                detail: found.modelGuess?.displayName,
                                symbol: "printer"
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text("Nearby printers", bundle: .module)
            } footer: {
                Text(
                    """
                    If your printer is not listed, close the NIIMBOT app — a \
                    printer will only talk to one device at a time.
                    """,
                    bundle: .module
                )
            }
        }
        // Scanning starts on its own: arriving here having tapped Print means
        // finding a printer is the only thing the user can want.
        .onAppear { printer.startScanning() }
        .onDisappear { printer.stopScanning() }
    }

    // MARK: - Helpers

    /// Printers connected to before, most recent first.
    private var knownPrinters: [SavedPrinter] {
        (try? context.fetch(
            FetchDescriptor<SavedPrinter>(
                sortBy: [SortDescriptor(\.lastConnectedAt, order: .reverse)]
            )
        )) ?? []
    }

    private var pages: [LabelDocument] { document.resolvedPages() }

    /// Fields that would print as `{{braces}}` if this were sent now.
    private var unresolvedMarkers: Set<String> { document.unresolvedMarkers() }

    private var previewDocument: LabelDocument {
        pages.indices.contains(previewIndex) ? pages[previewIndex] : document
    }

    private var totalLabels: Int { pages.count * copies }

    /// Darkness levels named for what they do, not numbered.
    private func densityName(_ level: Int, model: PrinterModelInfo) -> String {
        let span = max(1, model.densityMax - model.densityMin)
        let position = Double(level - model.densityMin) / Double(span)
        let name = switch position {
        case ..<0.2: String(localized: "Lightest", bundle: .module)
        case ..<0.45: String(localized: "Light", bundle: .module)
        case ..<0.7: String(localized: "Normal", bundle: .module)
        case ..<0.9: String(localized: "Dark", bundle: .module)
        default: String(localized: "Darkest", bundle: .module)
        }
        return "\(level) · \(name)"
    }
}

/// Paste a list, get one label per line.
struct BatchDataView: View {
    @Binding var document: LabelDocument

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var mode: Mode = .lines

    enum Mode: String, CaseIterable, Identifiable {
        case lines
        case table
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section {
                Picker(selection: $mode) {
                    Text("One name per line", bundle: .module).tag(Mode.lines)
                    Text("Pasted from a spreadsheet", bundle: .module).tag(Mode.table)
                } label: {
                    Text("What are you pasting?", bundle: .module)
                }
                .pickerStyle(.segmented)
            }

            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 180)
                    .font(.body.monospaced())
                    #if os(iOS)
                    .autocorrectionDisabled()
                    #endif
            } header: {
                Text(mode == .lines ? "Your list" : "Your table", bundle: .module)
            } footer: {
                Text(
                    mode == .lines
                        ? "One label will be printed for each line."
                        : "The first row should name the columns, e.g. name, class.",
                    bundle: .module
                )
            }

            if !dataSet.isEmpty {
                Section {
                    LabeledContent {
                        Text(dataSet.count, format: .number).monospacedDigit()
                    } label: {
                        Text("Labels", bundle: .module)
                    }
                    LabeledContent {
                        Text(dataSet.columns.joined(separator: ", "))
                            .foregroundStyle(.secondary)
                    } label: {
                        Text("Columns", bundle: .module)
                    }

                    ForEach(missingFields, id: \.self) { field in
                        Label {
                            Text("The label uses {{\(field)}}, which your data has no column for.", bundle: .module)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                        }
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                } header: {
                    Text("Ready to merge", bundle: .module)
                }
            }

            if !document.placeholders.isEmpty {
                Section {
                    ForEach(Array(document.placeholders).sorted(), id: \.self) { field in
                        Text(verbatim: "{{\(field)}}").font(.callout.monospaced())
                    }
                } header: {
                    Text("Fields on this label", bundle: .module)
                } footer: {
                    Text(
                        "Add these to your label as {{name}} and they will be filled in from your data.",
                        bundle: .module
                    )
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text("Print a list", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: { Text("Cancel", bundle: .module) }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    document.dataSet = dataSet.isEmpty ? nil : dataSet
                    dismiss()
                } label: {
                    Text("Use this list", bundle: .module)
                }
                .disabled(dataSet.isEmpty)
            }
        }
        .onAppear {
            guard let existing = document.dataSet, !existing.isEmpty else { return }
            if existing.columns == ["name"] {
                text = existing.rows.compactMap { $0["name"] }.joined(separator: "\n")
            } else {
                mode = .table
                let header = existing.columns.joined(separator: ",")
                let rows = existing.rows.map { row in
                    existing.columns.map { row[$0] ?? "" }.joined(separator: ",")
                }
                text = ([header] + rows).joined(separator: "\n")
            }
        }
    }

    private var dataSet: LabelDataSet {
        switch mode {
        case .lines:
            LabelDataSet.fromLines(text, column: primaryField)
        case .table:
            // Tabs are what a spreadsheet actually puts on the clipboard.
            text.contains("\t")
                ? LabelDataSet.fromDelimitedText(text, delimiter: "\t")
                : LabelDataSet.fromDelimitedText(text)
        }
    }

    /// The field a one-per-line list fills.
    ///
    /// If the design uses exactly one field, a pasted list obviously fills that
    /// one, whatever it is called — asking the user to map it would be busywork.
    private var primaryField: String {
        let fields = document.placeholders
        if fields.count == 1, let only = fields.first { return only }
        return fields.contains("name") ? "name" : (fields.sorted().first ?? "name")
    }

    private var missingFields: [String] {
        document.placeholders.subtracting(dataSet.columns).sorted()
    }
}

/// Label size, orientation and margins.
struct LabelSetupView: View {
    @Binding var document: LabelDocument

    @Environment(PrinterController.self) private var printer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                TextField(
                    String(localized: "Name", bundle: .module),
                    text: $document.name,
                    prompt: Text("Untitled label", bundle: .module)
                )
            }

            Section {
                LabelSizePicker(size: $document.size, model: printer.model)

                Picker(selection: $document.orientation) {
                    Text("Portrait", bundle: .module).tag(LabelOrientation.portrait)
                    Text("Landscape", bundle: .module).tag(LabelOrientation.landscape)
                } label: {
                    Text("Orientation", bundle: .module)
                }
            } header: {
                Text("Label", bundle: .module)
            }

            Section {
                Slider(
                    value: Binding(
                        get: { document.margins.top },
                        set: { document.margins = LabelInsets(all: $0) }
                    ),
                    in: 0 ... 6
                ) {
                    Text("Margin", bundle: .module)
                } minimumValueLabel: {
                    Text(verbatim: "0").font(.caption2)
                } maximumValueLabel: {
                    Text(verbatim: "6").font(.caption2)
                }

                Toggle(isOn: $document.isInverted) {
                    Text("White on black", bundle: .module)
                }
            } header: {
                Text("Layout", bundle: .module)
            } footer: {
                Text(
                    "A margin keeps the design clear of the die-cut edge, which is never perfectly aligned.",
                    bundle: .module
                )
            }

            if !document.overflowingElements().isEmpty {
                Section {
                    Label {
                        Text(
                            "\(document.overflowingElements().count) items are outside the label and will be cut off.",
                            bundle: .module
                        )
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.callout)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text("Label setup", bundle: .module))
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


/// One printer in a list: its name, what it is, and an icon saying whether the
/// app has met it before.
private struct PrinterRow: View {
    let name: String
    let detail: String?
    let symbol: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(.tint)
        }
        .contentShape(.rect)
    }
}
