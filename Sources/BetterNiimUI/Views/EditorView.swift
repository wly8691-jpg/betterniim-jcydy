import LabelKit
import NiimbotKit
import StencilKit
import SwiftData
import SwiftUI

/// The design surface: a canvas, an inspector, and the way to print.
struct EditorView: View {
    let request: EditorRequest

    @Environment(AppModel.self) private var appModel
    @Environment(PrinterController.self) private var printer
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var document: LabelDocument
    @State private var selection: UUID?
    @State private var history: [LabelDocument] = []
    @State private var future: [LabelDocument] = []
    @State private var showingInspector = false
    @State private var showingLabelSetup = false
    @State private var showingBatch = false
    @State private var showingPrint = false
    @State private var showingArtworkPicker = false
    @State private var showingBorderPicker = false
    @State private var previewPage = 0

    init(request: EditorRequest) {
        self.request = request
        _document = State(initialValue: request.document)
    }

    var body: some View {
        NavigationStack {
            Group {
                #if os(macOS)
                splitEditor
                #else
                if sizeClass == .regular {
                    splitEditor
                } else {
                    compactEditor
                }
                #endif
            }
            .navigationTitle(document.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingLabelSetup) {
                NavigationStack {
                    LabelSetupView(document: $document)
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingBatch) {
                NavigationStack {
                    BatchDataView(document: $document)
                }
            }
            .sheet(isPresented: $showingPrint) {
                PrintSheet(document: printableDocument) { pages in
                    recordPrint(pages: pages)
                }
                .printSheetPresentation()
            }
            .sheet(isPresented: $showingBorderPicker) {
                NavigationStack {
                    BorderPickerView { kind in addBorder(kind) }
                }
            }
            .sheet(isPresented: $showingArtworkPicker) {
                NavigationStack {
                    ArtworkPickerView { identifier in
                        addSymbol(identifier)
                    }
                }
            }
            #if os(iOS)
            .sheet(isPresented: $showingInspector) {
                NavigationStack {
                    InspectorView(document: $document, selection: $selection)
                }
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            }
            #endif
        }
        .onDisappear(perform: save)
    }

    // MARK: - Layouts

    private var splitEditor: some View {
        HStack(spacing: 0) {
            canvas
            Divider()
            InspectorView(document: $document, selection: $selection)
                .frame(width: 320)
        }
    }

    private var compactEditor: some View {
        canvas
            .safeAreaBar(edge: .bottom) {
                ElementToolbar(
                    onAdd: add,
                    onArtwork: { showingArtworkPicker = true },
                    onBorder: { showingBorderPicker = true },
                    hasSelection: selection != nil,
                    onInspect: { showingInspector = true }
                )
            }
    }

    private var canvas: some View {
        LabelCanvasView(
            document: $document,
            selection: $selection,
            printHeadWidthMM: printer.model?.printableWidthMM,
            showsRulers: appModel.showsRulers,
            snapsToGuides: appModel.snapsToGuides,
            onBeginChange: pushHistory
        )
        .background(Color(.secondarySystemBackgroundCompat))
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                save()
                dismiss()
            } label: {
                Text("Done", bundle: .module)
            }
        }

        #if os(macOS)
        ToolbarItemGroup {
            addMenu
            Button {
                undo()
            } label: {
                Label {
                    Text("Undo", bundle: .module)
                } icon: {
                    Image(systemName: "arrow.uturn.backward")
                }
            }
            .disabled(history.isEmpty)
            Button {
                redo()
            } label: {
                Label {
                    Text("Redo", bundle: .module)
                } icon: {
                    Image(systemName: "arrow.uturn.forward")
                }
            }
            .disabled(future.isEmpty)
        }
        #else
        ToolbarItem(placement: .topBarTrailing) {
            addMenu
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                undo()
            } label: {
                Label {
                    Text("Undo", bundle: .module)
                } icon: {
                    Image(systemName: "arrow.uturn.backward")
                }
            }
            .disabled(history.isEmpty)
        }
        #endif

        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button {
                    showingLabelSetup = true
                } label: {
                    Label {
                        Text("Label setup", bundle: .module)
                    } icon: {
                        Image(systemName: "ruler")
                    }
                }
                Button {
                    showingBatch = true
                } label: {
                    Label {
                        Text("Print a list", bundle: .module)
                    } icon: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                }
                Divider()
                ShareLink(item: LabelDocumentFile(document: document), preview: SharePreview(document.name)) {
                    Label {
                        Text("Share", bundle: .module)
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            } label: {
                Label {
                    Text("More", bundle: .module)
                } icon: {
                    Image(systemName: "ellipsis")
                }
            }
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                showingPrint = true
            } label: {
                Label {
                    Text("Print", bundle: .module)
                } icon: {
                    Image(systemName: "printer")
                }
            }
            .buttonStyle(.glassProminent)
        }
    }

    private var addMenu: some View {
        Menu {
            Button { add(.text) } label: {
                Label {
                    Text("Text", bundle: .module)
                } icon: {
                    Image(systemName: "textformat")
                }
            }
            .accessibilityIdentifier("add.text")
            Button { showingArtworkPicker = true } label: {
                Label {
                    Text("Artwork", bundle: .module)
                } icon: {
                    Image(systemName: "sparkles")
                }
            }
            .accessibilityIdentifier("add.artwork")
            Button { add(.qr) } label: {
                Label {
                    Text("QR code", bundle: .module)
                } icon: {
                    Image(systemName: "qrcode")
                }
            }
            .accessibilityIdentifier("add.qr")
            Button { add(.barcode) } label: {
                Label {
                    Text("Barcode", bundle: .module)
                } icon: {
                    Image(systemName: "barcode")
                }
            }
            .accessibilityIdentifier("add.barcode")
            Divider()
            // A submenu rather than a button: "Shape" alone dropped a rounded
            // rectangle on the label and left the user to go and change it in
            // the inspector, which is two steps to reach the one they wanted.
            Menu {
                ForEach(ShapeKind.allCases, id: \.self) { kind in
                    Button { add(.shape, shape: kind) } label: {
                        Label {
                            Text(sharedShapeName(kind))
                        } icon: {
                            Image(systemName: shapeSymbol(kind))
                        }
                    }
                }
            } label: {
                Label {
                    Text("Shape", bundle: .module)
                } icon: {
                    Image(systemName: "square.on.circle")
                }
            }
            .accessibilityIdentifier("add.shape")
            Button { showingBorderPicker = true } label: {
                Label {
                    Text("Border", bundle: .module)
                } icon: {
                    Image(systemName: "square.dashed")
                }
            }
            .accessibilityIdentifier("add.border")
            Button { add(.line) } label: {
                Label {
                    Text("Line", bundle: .module)
                } icon: {
                    Image(systemName: "line.diagonal")
                }
            }
            .accessibilityIdentifier("add.line")
            Button { add(.table) } label: {
                Label {
                    Text("Table", bundle: .module)
                } icon: {
                    Image(systemName: "tablecells")
                }
            }
            .accessibilityIdentifier("add.table")
        } label: {
            Label {
                Text("Add", bundle: .module)
            } icon: {
                Image(systemName: "plus")
            }
        }
    }

    // MARK: - Editing

    enum ElementKind { case text, qr, barcode, shape, line, table }

    /// Place a border around the whole label.
    ///
    /// Sized to the full label rather than the content area: a border is the
    /// edge of the thing, and insetting it to the margins would leave a band of
    /// blank paper outside it that reads as a mistake.
    private func addBorder(_ kind: BorderKind) {
        pushHistory()
        let element = LabelElement(
            frame: LabelRect(
                x: 0, y: 0,
                width: document.renderedSize.width,
                height: document.renderedSize.height
            ),
            content: .border(BorderContent(kind: kind, lineWidth: 0.5, inset: 1))
        )
        document.add(element)
        selection = element.id
    }

    private func add(_ kind: ElementKind, shape: ShapeKind? = nil) {
        pushHistory()
        let area = document.contentBounds
        let frame = LabelRect(
            x: area.x + area.width * 0.1,
            y: area.y + area.height * 0.3,
            width: area.width * 0.8,
            height: area.height * 0.4
        )

        let content: ElementContent = switch kind {
        case .text:
            .text(
                TextContent(
                    string: String(localized: "Text", bundle: .module),
                    fontIdentifier: document.defaultFontIdentifier
                )
            )
        case .qr:
            .qrCode(QRContent(value: "https://slop.place"))
        case .barcode:
            .barcode(BarcodeContent(value: "BN-0001"))
        case .shape:
            .shape(ShapeContent(kind: shape ?? .roundedRectangle, fill: .none, stroke: .regular))
        case .line:
            .line(LineContent())
        case .table:
            .table(TableContent(columns: 2, rows: 2))
        }

        // A QR code is square, so it is placed square rather than stretched to
        // the default frame — a stretched QR code will not scan.
        let placed: LabelRect = if kind == .qr {
            LabelRect(
                x: area.midX - min(area.width, area.height) * 0.35,
                y: area.midY - min(area.width, area.height) * 0.35,
                width: min(area.width, area.height) * 0.7,
                height: min(area.width, area.height) * 0.7
            )
        } else {
            frame
        }

        let element = LabelElement(frame: placed, content: content)
        document.add(element)
        selection = element.id
    }

    private func addSymbol(_ identifier: String) {
        pushHistory()
        let area = document.contentBounds
        let side = min(area.width, area.height) * 0.6
        let content = ClipartCatalog.shared.symbolContent(for: identifier)
            ?? SymbolContent(identifier: identifier)
        let element = LabelElement(
            frame: LabelRect(
                x: area.midX - side / 2, y: area.midY - side / 2, width: side, height: side
            ),
            content: .symbol(content)
        )
        document.add(element)
        selection = element.id
    }

    private func pushHistory() {
        history.append(document)
        // Twenty steps is enough to undo a wrong move without holding a whole
        // session of documents, each of which may embed a photograph.
        if history.count > 20 { history.removeFirst() }
        future.removeAll()
    }

    private func undo() {
        guard let previous = history.popLast() else { return }
        future.append(document)
        document = previous
        if let selection, document.element(id: selection) == nil { self.selection = nil }
    }

    private func redo() {
        guard let next = future.popLast() else { return }
        history.append(document)
        document = next
    }

    // MARK: - Saving

    private var printableDocument: LabelDocument { document }

    private func save() {
        guard !document.elements.isEmpty || request.savedLabelID != nil else { return }

        if let id = request.savedLabelID {
            let descriptor = FetchDescriptor<SavedLabel>(
                predicate: #Predicate { $0.id == id }
            )
            if let existing = try? context.fetch(descriptor).first {
                existing.update(with: document)
                Task { await ThumbnailRenderer.shared.invalidate(id) }
                return
            }
        }
        context.insert(SavedLabel(document: document))
    }

    private func recordPrint(pages: Int) {
        guard let id = request.savedLabelID else { return }
        let descriptor = FetchDescriptor<SavedLabel>(predicate: #Predicate { $0.id == id })
        try? context.fetch(descriptor).first?.recordPrint(pages: pages)
    }
}

/// The row of add buttons under the canvas on iPhone.
private struct ElementToolbar: View {
    var onAdd: (EditorView.ElementKind, ShapeKind?) -> Void
    var onArtwork: () -> Void
    var onBorder: () -> Void
    var hasSelection: Bool
    var onInspect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // The tools share one glass container so they merge into a single
            // pill; the inspector button stays outside it so the two never
            // flow into each other when the row is scrolled to its end.
            GlassEffectContainer(spacing: 12) {
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        toolButton("textformat", String(localized: "Text", bundle: .module)) {
                            onAdd(.text, nil)
                        }
                        toolButton(
                            "sparkles", String(localized: "Artwork", bundle: .module),
                            action: onArtwork
                        )
                        toolButton("qrcode", String(localized: "QR code", bundle: .module)) {
                            onAdd(.qr, nil)
                        }
                        toolButton("barcode", String(localized: "Barcode", bundle: .module)) {
                            onAdd(.barcode, nil)
                        }
                        // A menu button: tapping opens the shape list rather
                        // than dropping a rectangle the user then has to change.
                        Menu {
                            ForEach(ShapeKind.allCases, id: \.self) { kind in
                                Button { onAdd(.shape, kind) } label: {
                                    Label {
                                        Text(sharedShapeName(kind))
                                    } icon: {
                                        Image(systemName: shapeSymbol(kind))
                                    }
                                }
                            }
                        } label: {
                            toolLabel(
                                "square.on.circle",
                                String(localized: "Shape", bundle: .module)
                            )
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .accessibilityLabel(Text("Shape", bundle: .module))
                        .accessibilityIdentifier("tool.square.on.circle")
                        toolButton(
                            "square.dashed", String(localized: "Border", bundle: .module),
                            action: onBorder
                        )
                        toolButton("line.diagonal", String(localized: "Line", bundle: .module)) {
                            onAdd(.line, nil)
                        }
                        toolButton("tablecells", String(localized: "Table", bundle: .module)) {
                            onAdd(.table, nil)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
            }

            Button(action: onInspect) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 16))
                    Text("Edit", bundle: .module).font(.subheadline.weight(.medium))
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .fixedSize()
            }
            .buttonStyle(hasSelection ? AnyPrimitiveStyle(.glassProminent) : AnyPrimitiveStyle(.glass))
            .buttonBorderShape(.capsule)
            .disabled(!hasSelection)
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    /// A labelled tool.
    ///
    /// The icons alone were a guessing game: a teacher opening the editor for
    /// the first time should not have to work out that the sparkles mean
    /// clip art. The word costs a little width on a row that already scrolls.
    private func toolButton(
        _ symbol: String,
        _ title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            toolLabel(symbol, title)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .accessibilityLabel(title)
        // Now that the tools carry visible text, their labels collide with the
        // identically named items in the Add menu. An identifier keeps the two
        // tellable apart from a UI test without changing what anyone sees.
        .accessibilityIdentifier("tool.\(symbol)")
        .help(title)
    }

    private func toolLabel(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 16))
            Text(title).font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .fixedSize()
    }
}

/// Erases a primitive button style so a control can switch between two.
struct AnyPrimitiveStyle: PrimitiveButtonStyle {
    private let make: (Configuration) -> AnyView

    init<S: PrimitiveButtonStyle>(_ style: S) {
        make = { configuration in AnyView(style.makeBody(configuration: configuration)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        make(configuration)
    }
}

/// The name shown for a shape, shared by the add menu and the inspector.
func sharedShapeName(_ kind: ShapeKind) -> String {
    switch kind {
    case .rectangle: String(localized: "Rectangle", bundle: .module)
    case .roundedRectangle: String(localized: "Rounded rectangle", bundle: .module)
    case .ellipse: String(localized: "Ellipse", bundle: .module)
    case .triangle: String(localized: "Triangle", bundle: .module)
    case .diamond: String(localized: "Diamond", bundle: .module)
    case .star: String(localized: "Star", bundle: .module)
    case .hexagon: String(localized: "Hexagon", bundle: .module)
    case .arrow: String(localized: "Arrow", bundle: .module)
    case .speechBubble: String(localized: "Speech bubble", bundle: .module)
    case .heart: String(localized: "Heart", bundle: .module)
    case .cloud: String(localized: "Cloud", bundle: .module)
    case .shield: String(localized: "Shield", bundle: .module)
    case .banner: String(localized: "Banner", bundle: .module)
    }
}

/// An SF Symbol that looks like the shape, so the menu can be read at a glance.
func shapeSymbol(_ kind: ShapeKind) -> String {
    switch kind {
    case .rectangle: "rectangle"
    case .roundedRectangle: "rectangle.roundedtop"
    case .ellipse: "oval"
    case .triangle: "triangle"
    case .diamond: "diamond"
    case .star: "star"
    case .hexagon: "hexagon"
    case .arrow: "arrowshape.right"
    case .speechBubble: "bubble.left"
    case .heart: "heart"
    case .cloud: "cloud"
    case .shield: "shield"
    case .banner: "flag"
    }
}

/// The name shown for a border style.
func borderName(_ kind: BorderKind) -> String {
    switch kind {
    case .line: String(localized: "Plain line", bundle: .module)
    case .double: String(localized: "Double line", bundle: .module)
    case .triple: String(localized: "Triple line", bundle: .module)
    case .thickThin: String(localized: "Thick and thin", bundle: .module)
    case .thinThick: String(localized: "Thin and thick", bundle: .module)
    case .rounded: String(localized: "Rounded", bundle: .module)
    case .dashed: String(localized: "Dashed", bundle: .module)
    case .dotted: String(localized: "Dotted", bundle: .module)
    case .dashDot: String(localized: "Dash and dot", bundle: .module)
    case .hairlineInset: String(localized: "Fine double", bundle: .module)
    case .sketchy: String(localized: "Hand drawn", bundle: .module)
    case .corners: String(localized: "Corners only", bundle: .module)
    case .cut: String(localized: "Cut corners", bundle: .module)
    case .ticket: String(localized: "Ticket", bundle: .module)
    case .tab: String(localized: "Folder tab", bundle: .module)
    case .brackets: String(localized: "Brackets", bundle: .module)
    case .scallop: String(localized: "Scalloped", bundle: .module)
    case .scallopInward: String(localized: "Scalloped inward", bundle: .module)
    case .doubleScallop: String(localized: "Double scallop", bundle: .module)
    case .wave: String(localized: "Wavy", bundle: .module)
    case .zigzag: String(localized: "Zigzag", bundle: .module)
    case .ricRac: String(localized: "Ric-rac", bundle: .module)
    case .rope: String(localized: "Rope", bundle: .module)
    case .chain: String(localized: "Chain", bundle: .module)
    case .loops: String(localized: "Loops", bundle: .module)
    case .chevrons: String(localized: "Chevrons", bundle: .module)
    case .castle: String(localized: "Castle", bundle: .module)
    case .steps: String(localized: "Steps", bundle: .module)
    case .spikes: String(localized: "Spikes", bundle: .module)
    case .grass: String(localized: "Grass", bundle: .module)
    case .bubbles: String(localized: "Bubbles", bundle: .module)
    case .stars: String(localized: "Stars", bundle: .module)
    case .hearts: String(localized: "Hearts", bundle: .module)
    case .flowers: String(localized: "Flowers", bundle: .module)
    case .daisies: String(localized: "Daisies", bundle: .module)
    case .leaves: String(localized: "Leaves", bundle: .module)
    case .apples: String(localized: "Apples", bundle: .module)
    case .pencils: String(localized: "Pencils", bundle: .module)
    case .suns: String(localized: "Suns", bundle: .module)
    case .clouds: String(localized: "Clouds", bundle: .module)
    case .raindrops: String(localized: "Raindrops", bundle: .module)
    case .snowflakes: String(localized: "Snowflakes", bundle: .module)
    case .paws: String(localized: "Paw prints", bundle: .module)
    case .balloons: String(localized: "Balloons", bundle: .module)
    case .bows: String(localized: "Bows", bundle: .module)
    case .crowns: String(localized: "Crowns", bundle: .module)
    case .candies: String(localized: "Sweets", bundle: .module)
    case .beads: String(localized: "Beads", bundle: .module)
    case .diamonds: String(localized: "Diamonds", bundle: .module)
    case .pennants: String(localized: "Bunting", bundle: .module)
    case .checks: String(localized: "Ticks", bundle: .module)
    case .plusses: String(localized: "Crosses", bundle: .module)
    case .vine: String(localized: "Vine", bundle: .module)
    case .ivy: String(localized: "Ivy", bundle: .module)
    case .laurel: String(localized: "Laurel", bundle: .module)
    case .rosevine: String(localized: "Roses", bundle: .module)
    case .curls: String(localized: "Curls", bundle: .module)
    case .swirls: String(localized: "Swirls", bundle: .module)
    case .filigree: String(localized: "Filigree", bundle: .module)
    case .lace: String(localized: "Lace", bundle: .module)
    case .garland: String(localized: "Garland", bundle: .module)
    case .petals: String(localized: "Petals", bundle: .module)
    case .ribbon: String(localized: "Ribbon", bundle: .module)
    case .ornateCorners: String(localized: "Ornate corners", bundle: .module)
    case .notebook: String(localized: "Notebook", bundle: .module)
    case .grid: String(localized: "Grid", bundle: .module)
    case .graph: String(localized: "Graph paper", bundle: .module)
    case .dottedGrid: String(localized: "Dotted grid", bundle: .module)
    case .filmstrip: String(localized: "Film strip", bundle: .module)
    case .stitch: String(localized: "Stitched", bundle: .module)
    }
}

/// What to call a group of borders.
func borderFamilyName(_ family: BorderKind.Family) -> String {
    switch family {
    case .rules: String(localized: "Lines", bundle: .module)
    case .corners: String(localized: "Corners", bundle: .module)
    case .profiles: String(localized: "Edges", bundle: .module)
    case .flourishes: String(localized: "Flourishes", bundle: .module)
    case .motifs: String(localized: "Pictures", bundle: .module)
    case .paper: String(localized: "Paper", bundle: .module)
    }
}
