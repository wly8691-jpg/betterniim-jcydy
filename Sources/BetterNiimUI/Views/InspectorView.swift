import LabelKit
import NiimbotKit
import StencilKit
import SwiftUI

/// Properties of whatever is selected.
struct InspectorView: View {
    @Binding var document: LabelDocument
    @Binding var selection: UUID?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            if let element = selectedElement {
                content(for: element)
                positionSection(element)
                arrangeSection(element)
            } else {
                Section {
                    ContentUnavailableView {
                        Label {
                            Text("Nothing selected", bundle: .module)
                        } icon: {
                            Image(systemName: "hand.tap")
                        }
                    } description: {
                        Text("Tap something on the label to change it.", bundle: .module)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text("Edit", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button { dismiss() } label: { Text("Done", bundle: .module) }
            }
        }
        #endif
    }

    private var selectedElement: LabelElement? {
        selection.flatMap { document.element(id: $0) }
    }

    // MARK: - Per-kind properties

    @ViewBuilder
    private func content(for element: LabelElement) -> some View {
        switch element.content {
        case let .text(text): textSection(element, text)
        case let .barcode(barcode): barcodeSection(element, barcode)
        case let .qrCode(code): qrSection(element, code)
        case let .symbol(symbol): symbolSection(element, symbol)
        case let .shape(shape): shapeSection(element, shape)
        case let .border(border): borderSection(element, border)
        case let .line(line): lineSection(element, line)
        case let .table(table): tableSection(element, table)
        case let .image(image): imageSection(element, image)
        }
    }

    private func textSection(_ element: LabelElement, _ text: TextContent) -> some View {
        Section {
            TextField(
                String(localized: "Text", bundle: .module),
                text: bind(element, \.string, in: text) { .text($0) },
                axis: .vertical
            )
            .lineLimit(1 ... 4)

            PlaceholderPicker(
                columns: document.dataSet?.columns ?? [],
                onInsert: { marker in
                    var updated = text
                    // Appended rather than inserted at the caret: SwiftUI does
                    // not expose the selection, and a marker at the end is
                    // trivially draggable into place, whereas a marker in the
                    // wrong place is not obviously the app's fault.
                    if !updated.string.isEmpty, !updated.string.hasSuffix(" ") {
                        updated.string += " "
                    }
                    updated.string += marker
                    var copy = element
                    copy.content = .text(updated)
                    document.update(copy)
                }
            )

            FontPickerLink(
                selection: bind(element, \.fontIdentifier, in: text) { .text($0) },
                title: "Font",
                offersLabelDefault: true
            )

            HStack(spacing: 18) {
                Toggle(isOn: bind(element, \.isBold, in: text) { .text($0) }) {
                    Image(systemName: "bold")
                }
                Toggle(isOn: bind(element, \.isItalic, in: text) { .text($0) }) {
                    Image(systemName: "italic")
                }
                Toggle(isOn: bind(element, \.isUnderlined, in: text) { .text($0) }) {
                    Image(systemName: "underline")
                }
                Toggle(isOn: bind(element, \.isUppercased, in: text) { .text($0) }) {
                    Image(systemName: "textformat.size.larger")
                }
                Toggle(isOn: bind(element, \.isInverted, in: text) { .text($0) }) {
                    Image(systemName: "circle.lefthalf.filled")
                }
            }
            .toggleStyle(.button)
            .buttonStyle(.glass)
            .labelsHidden()

            Picker(selection: bind(element, \.horizontalAlignment, in: text) { .text($0) }) {
                Image(systemName: "text.alignleft").tag(HorizontalAlignment.leading)
                Image(systemName: "text.aligncenter").tag(HorizontalAlignment.center)
                Image(systemName: "text.alignright").tag(HorizontalAlignment.trailing)
            } label: {
                Text("Alignment", bundle: .module)
            }
            .pickerStyle(.segmented)

            Toggle(isOn: bind(element, \.autoShrink, in: text) { .text($0) }) {
                Text("Shrink to fit", bundle: .module)
            }

            if !text.autoShrink {
                Stepper(value: sizeBinding(element, text), in: 4 ... 200, step: 1) {
                    LabeledContent {
                        Text(verbatim: "\(Int(text.fontSize ?? 12)) pt").monospacedDigit()
                    } label: {
                        Text("Size", bundle: .module)
                    }
                }
            }
        } header: {
            Text("Text", bundle: .module)
        }
    }

    private func barcodeSection(_ element: LabelElement, _ barcode: BarcodeContent) -> some View {
        Section {
            TextField(
                String(localized: "Value", bundle: .module),
                text: bind(element, \.value, in: barcode) { .barcode($0) }
            )
            .font(.body.monospaced())
            #if os(iOS)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            #endif

            Picker(selection: bind(element, \.symbology, in: barcode) { .barcode($0) }) {
                ForEach(BarcodeSymbology.allCases, id: \.self) { symbology in
                    Text(symbology.displayName).tag(symbology)
                }
            } label: {
                Text("Barcode type", bundle: .module)
            }

            Toggle(isOn: bind(element, \.showsText, in: barcode) { .barcode($0) }) {
                Text("Show the value", bundle: .module)
            }

            if let error = BarcodeEncoder.validate(barcode.value, symbology: barcode.symbology) {
                Label {
                    Text(error.description)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.caption)
                .foregroundStyle(.orange)
            }
        } header: {
            Text("Barcode", bundle: .module)
        }
    }

    private func qrSection(_ element: LabelElement, _ code: QRContent) -> some View {
        Section {
            TextField(
                String(localized: "Value", bundle: .module),
                text: bind(element, \.value, in: code) { .qrCode($0) },
                axis: .vertical
            )
            .lineLimit(1 ... 3)
            #if os(iOS)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            #endif

            Picker(selection: bind(element, \.correctionLevel, in: code) { .qrCode($0) }) {
                Text("Low", bundle: .module).tag(QRCorrectionLevel.low)
                Text("Medium", bundle: .module).tag(QRCorrectionLevel.medium)
                Text("High", bundle: .module).tag(QRCorrectionLevel.quartile)
                Text("Highest", bundle: .module).tag(QRCorrectionLevel.high)
            } label: {
                Text("Error correction", bundle: .module)
            }
        } header: {
            Text("QR code", bundle: .module)
        } footer: {
            Text(
                "Higher correction still scans when part of the label is scuffed, but makes the code denser.",
                bundle: .module
            )
        }
    }

    private func symbolSection(_ element: LabelElement, _ symbol: SymbolContent) -> some View {
        Section {
            LabeledContent {
                Text(
                    ClipartCatalog.shared.entry(for: symbol.identifier)?.name
                        ?? symbol.identifier
                )
                .foregroundStyle(.secondary)
            } label: {
                Text("Drawing", bundle: .module)
            }

            Toggle(isOn: bind(element, \.isFilled, in: symbol) { .symbol($0) }) {
                Text("Filled", bundle: .module)
            }

            if !symbol.isFilled {
                Slider(
                    value: bind(element, \.strokeWidth, in: symbol) { .symbol($0) },
                    in: 0.2 ... 2.0
                ) {
                    Text("Line width", bundle: .module)
                }
            }
        } header: {
            Text("Artwork", bundle: .module)
        }
    }

    private func borderSection(_ element: LabelElement, _ border: BorderContent) -> some View {
        Section {
            Picker(selection: bind(element, \.kind, in: border) { .border($0) }) {
                ForEach(BorderKind.allCases, id: \.self) { kind in
                    Text(borderName(kind)).tag(kind)
                }
            } label: {
                Text("Border", bundle: .module)
            }

            Slider(
                value: bind(element, \.lineWidth, in: border) { .border($0) },
                in: 0.2 ... 2
            ) {
                Text("Thickness", bundle: .module)
            }

            // Only the repeating styles have a motif to size, so the control
            // would be inert for the rest.
            if border.kind.hasMotif {
                Slider(
                    value: bind(element, \.motifSize, in: border) { .border($0) },
                    in: 1 ... 10
                ) {
                    Text("Spacing", bundle: .module)
                }
            }
        } header: {
            Text("Border", bundle: .module)
        }
    }

    private func shapeSection(_ element: LabelElement, _ shape: ShapeContent) -> some View {
        Section {
            Picker(selection: bind(element, \.kind, in: shape) { .shape($0) }) {
                ForEach(ShapeKind.allCases, id: \.self) { kind in
                    Text(sharedShapeName(kind)).tag(kind)
                }
            } label: {
                Text("Shape", bundle: .module)
            }

            Picker(selection: bind(element, \.fill, in: shape) { .shape($0) }) {
                ForEach(LabelKit.FillStyle.allCases, id: \.self) { fill in
                    Text(fillName(fill)).tag(fill)
                }
            } label: {
                Text("Fill", bundle: .module)
            }

            Slider(
                value: bind(element, \.stroke.width, in: shape) { .shape($0) },
                in: 0 ... 2
            ) {
                Text("Outline", bundle: .module)
            }
        } header: {
            Text("Shape", bundle: .module)
        }
    }

    private func lineSection(_ element: LabelElement, _ line: LineContent) -> some View {
        Section {
            Slider(
                value: bind(element, \.stroke.width, in: line) { .line($0) },
                in: 0.1 ... 2
            ) {
                Text("Thickness", bundle: .module)
            }
            Stepper(value: bind(element, \.repeatCount, in: line) { .line($0) }, in: 1 ... 20) {
                LabeledContent {
                    Text(line.repeatCount, format: .number).monospacedDigit()
                } label: {
                    Text("Lines", bundle: .module)
                }
            }
            if line.repeatCount > 1 {
                Slider(
                    value: bind(element, \.repeatSpacing, in: line) { .line($0) },
                    in: 1 ... 12
                ) {
                    Text("Spacing", bundle: .module)
                }
            }
        } header: {
            Text("Line", bundle: .module)
        }
    }

    private func tableSection(_ element: LabelElement, _ table: TableContent) -> some View {
        Section {
            Stepper(value: bind(element, \.columns, in: table) { .table($0) }, in: 1 ... 8) {
                LabeledContent {
                    Text(table.columns, format: .number).monospacedDigit()
                } label: {
                    Text("Columns", bundle: .module)
                }
            }
            Stepper(value: bind(element, \.rows, in: table) { .table($0) }, in: 1 ... 12) {
                LabeledContent {
                    Text(table.rows, format: .number).monospacedDigit()
                } label: {
                    Text("Rows", bundle: .module)
                }
            }
            Toggle(isOn: bind(element, \.hasHeaderRow, in: table) { .table($0) }) {
                Text("Bold first row", bundle: .module)
            }
        } header: {
            Text("Table", bundle: .module)
        }
    }

    private func imageSection(_ element: LabelElement, _ image: ImageContent) -> some View {
        Section {
            Picker(selection: bind(element, \.ditherMode, in: image) { .image($0) }) {
                ForEach(DitherMode.allCases, id: \.self) { mode in
                    Text(mode.displayName).tag(mode)
                }
            } label: {
                Text("Conversion", bundle: .module)
            }
            Slider(
                value: bind(element, \.threshold, in: image) { .image($0) },
                in: 0.1 ... 0.9
            ) {
                Text("Darkness", bundle: .module)
            }
            Toggle(isOn: bind(element, \.isInverted, in: image) { .image($0) }) {
                Text("Invert", bundle: .module)
            }
            Toggle(isOn: bind(element, \.removesBackground, in: image) { .image($0) }) {
                Text("Drop white background", bundle: .module)
            }
        } header: {
            Text("Photo", bundle: .module)
        } footer: {
            Text(
                "A thermal printer has no greys, so a photo is turned into a pattern of dots.",
                bundle: .module
            )
        }
    }

    // MARK: - Position and arrangement

    private func positionSection(_ element: LabelElement) -> some View {
        Section {
            MeasureField(
                title: String(localized: "X", bundle: .module),
                value: frameBinding(element, \.origin.x)
            )
            MeasureField(
                title: String(localized: "Y", bundle: .module),
                value: frameBinding(element, \.origin.y)
            )
            MeasureField(
                title: String(localized: "Width", bundle: .module),
                value: frameBinding(element, \.size.width)
            )
            MeasureField(
                title: String(localized: "Height", bundle: .module),
                value: frameBinding(element, \.size.height)
            )
            Picker(selection: rotationBinding(element)) {
                Text(verbatim: "0°").tag(0.0)
                Text(verbatim: "90°").tag(90.0)
                Text(verbatim: "180°").tag(180.0)
                Text(verbatim: "270°").tag(270.0)
            } label: {
                Text("Rotation", bundle: .module)
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Position", bundle: .module)
        }
    }

    private func arrangeSection(_ element: LabelElement) -> some View {
        Section {
            ElementActions(document: $document, selection: $selection, element: element)
        }
    }

    // MARK: - Bindings

    /// Bind a property of a typed content payload back into the document.
    private func bind<Content, Value>(
        _ element: LabelElement,
        _ keyPath: WritableKeyPath<Content, Value>,
        in content: Content,
        wrap: @escaping (Content) -> ElementContent
    ) -> Binding<Value> {
        Binding(
            get: { content[keyPath: keyPath] },
            set: { newValue in
                var updated = content
                updated[keyPath: keyPath] = newValue
                var copy = element
                copy.content = wrap(updated)
                document.update(copy)
            }
        )
    }

    private func frameBinding(
        _ element: LabelElement,
        _ keyPath: WritableKeyPath<LabelRect, Double>
    ) -> Binding<Double> {
        Binding(
            get: { document.element(id: element.id)?.frame[keyPath: keyPath] ?? 0 },
            set: { newValue in
                guard var copy = document.element(id: element.id) else { return }
                copy.frame[keyPath: keyPath] = newValue
                document.update(copy)
            }
        )
    }

    private func rotationBinding(_ element: LabelElement) -> Binding<Double> {
        Binding(
            get: { document.element(id: element.id)?.rotation ?? 0 },
            set: { newValue in
                guard var copy = document.element(id: element.id) else { return }
                copy.rotation = newValue
                document.update(copy)
            }
        )
    }

    private func sizeBinding(_ element: LabelElement, _ text: TextContent) -> Binding<Double> {
        Binding(
            get: { text.fontSize ?? 12 },
            set: { newValue in
                var updated = text
                updated.fontSize = newValue
                var copy = element
                copy.content = .text(updated)
                document.update(copy)
            }
        )
    }

    // MARK: - Actions

    private func fillName(_ fill: LabelKit.FillStyle) -> String {
        switch fill {
        case .none: String(localized: "None", bundle: .module)
        case .solid: String(localized: "Solid", bundle: .module)
        case .halftone25: String(localized: "Light dots", bundle: .module)
        case .halftone50: String(localized: "Medium dots", bundle: .module)
        case .halftone75: String(localized: "Heavy dots", bundle: .module)
        case .diagonalStripes: String(localized: "Diagonal stripes", bundle: .module)
        case .horizontalStripes: String(localized: "Horizontal stripes", bundle: .module)
        case .verticalStripes: String(localized: "Vertical stripes", bundle: .module)
        case .crosshatch: String(localized: "Crosshatch", bundle: .module)
        }
    }
}

/// A millimetre field, in the monospaced face used for all measurements.
private struct MeasureField: View {
    let title: String
    @Binding var value: Double

    var body: some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField("", value: $value, format: .number.precision(.fractionLength(0 ... 1)))
                    .frame(width: 68)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                Text(verbatim: "mm").foregroundStyle(.secondary)
            }
        } label: {
            Text(title)
        }
    }
}
