import LabelKit
import NiimbotKit
import NiimbotTransport
import SwiftUI

/// Connect to a printer, and see what it has to say for itself.
struct PrinterView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(PrinterController.self) private var printer
    @State private var showingDiagnostics = false
    @State private var confirmingCalibration = false

    /// The stock the alignment label is printed on.
    ///
    /// The printer cannot report its label size, so this follows whatever size
    /// new designs use — which is the size the teacher has told the app about.
    private var alignmentSize: LabelSize {
        let size = appModel.defaultLabelSize
        guard let model = printer.model else { return size }
        return LabelSize(width: min(size.width, model.printableWidthMM), height: size.height)
    }

    var body: some View {
        @Bindable var printer = printer

        Form {
            if printer.state.isConnected {
                connectedSections
            } else {
                discoverySection
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Text("Printer", bundle: .module))
        .task {
            if !printer.state.isConnected { printer.startScanning() }
        }
        .onDisappear { printer.stopScanning() }
        .sheet(isPresented: $showingDiagnostics) {
            NavigationStack { DiagnosticsView() }
        }
        .confirmationDialog(
            Text("Calibrate the label gap?", bundle: .module),
            isPresented: $confirmingCalibration,
            titleVisibility: .visible
        ) {
            Button {
                Task { await printer.calibrate() }
            } label: {
                Text("Calibrate", bundle: .module)
            }
            Button(role: .cancel) {} label: { Text("Cancel", bundle: .module) }
        } message: {
            Text(
                "The printer will feed out several labels while it measures the gap between them.",
                bundle: .module
            )
        }
    }

    // MARK: - Not connected

    @ViewBuilder
    private var discoverySection: some View {
        if !printer.bluetooth.isUsable, printer.bluetooth != .unknown {
            Section {
                ContentUnavailableView {
                    Label {
                        Text("Bluetooth is not available", bundle: .module)
                    } icon: {
                        Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    }
                } description: {
                    Text(PrinterController.alert(for: printer.bluetooth).message)
                }
            }
        }

        Section {
            if printer.discovered.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Looking for printers", bundle: .module)
                        Text(
                            "Switch the printer on and hold it near this device.",
                            bundle: .module
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            } else {
                ForEach(printer.discovered) { found in
                    DiscoveredPrinterRow(printer: found) {
                        Task { await printer.connect(to: found.id.uuidString, named: found.name) }
                    }
                }
            }
        } header: {
            Text("Nearby printers", bundle: .module)
        } footer: {
            Text(
                """
                BetterNiim talks to the printer over Bluetooth and sends nothing \
                anywhere else.
                """,
                bundle: .module
            )
        }

        Section {
            Text(
                """
                If your printer is not listed, close the NIIMBOT app — a printer \
                will only talk to one device at a time.
                """,
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Connected

    @ViewBuilder
    private var connectedSections: some View {
        Section {
            PrinterHeaderCard()
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }

        if let model = printer.model {
            Section {
                LabeledContent {
                    Text(model.displayName)
                } label: {
                    Text("Model", bundle: .module)
                }
                LabeledContent {
                    SupportTierBadge(tier: model.supportTier)
                } label: {
                    Text("Support", bundle: .module)
                }
                LabeledContent {
                    Text("\(model.printheadPixels) dots · \(model.dpi) dpi", bundle: .module)
                        .monospacedDigit()
                } label: {
                    Text("Print head", bundle: .module)
                }
                LabeledContent {
                    Text(formattedMillimetres(model.printableWidthMM))
                        .monospacedDigit()
                } label: {
                    Text("Widest label", bundle: .module)
                }
                if let serial = printer.identity?.serialNumber, !serial.isEmpty {
                    LabeledContent {
                        Text(serial).font(.callout.monospaced())
                    } label: {
                        Text("Serial", bundle: .module)
                    }
                }
                if let software = printer.identity?.softwareVersion {
                    LabeledContent {
                        Text(software).monospacedDigit()
                    } label: {
                        Text("Firmware", bundle: .module)
                    }
                }
            } header: {
                Text("About this printer", bundle: .module)
            } footer: {
                if model.supportTier != .verified {
                    Text(
                        """
                        This model has not been tested on real hardware by the \
                        BetterNiim project. It should work; if it does, or does \
                        not, please say so on GitHub.
                        """,
                        bundle: .module
                    )
                }
            }
        }

        if let roll = printer.rollInfo, roll.tagPresent {
            Section {
                if let remaining = roll.remainingLabels {
                    LabeledContent {
                        Text("\(remaining) of \(roll.totalLabels)", bundle: .module).monospacedDigit()
                    } label: {
                        Text("Labels left", bundle: .module)
                    }
                    ProgressView(value: 1 - (roll.usedFraction ?? 0))
                        .tint(remaining < 10 ? .orange : .accentColor)
                }
                LabeledContent {
                    Text(LabelTypeName.of(roll.consumableType))
                } label: {
                    Text("Stock", bundle: .module)
                }
                if !roll.barcode.isEmpty {
                    LabeledContent {
                        Text(roll.barcode).font(.callout.monospaced())
                    } label: {
                        Text("Roll code", bundle: .module)
                    }
                }
            } header: {
                Text("Loaded roll", bundle: .module)
            }
        }

        Section {
            LabeledContent {
                HStack(spacing: 10) {
                    Button {
                        printer.verticalOffsetMM -= 0.1
                    } label: {
                        Image(systemName: "minus")
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)

                    Text(
                        printer.verticalOffsetMM.formatted(
                            .number.precision(.fractionLength(1)).sign(strategy: .always())
                        ) + " mm"
                    )
                    .font(.body.monospacedDigit())
                    .frame(minWidth: 68)

                    Button {
                        printer.verticalOffsetMM += 0.1
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
            } label: {
                Text("Move design down", bundle: .module)
            }

            Button {
                Task { await printer.printAlignmentLabel(size: alignmentSize) }
            } label: {
                Label {
                    Text("Print an alignment label", bundle: .module)
                } icon: {
                    Image(systemName: "ruler")
                }
            }

            if printer.verticalOffsetMM != 0 {
                Button {
                    printer.verticalOffsetMM = 0
                } label: {
                    Text("Reset to zero", bundle: .module)
                }
            }
        } header: {
            Text("Alignment", bundle: .module)
        } footer: {
            Text(
                """
                Print the alignment label and read the topmost number on its \
                scale — that is how many millimetres are being lost off the top. \
                Put it here and everything will sit square on the label.
                """,
                bundle: .module
            )
        }

        Section {
            Button {
                Task { await printer.printTestPage() }
            } label: {
                Label {
                    Text("Print a test label", bundle: .module)
                } icon: {
                    Image(systemName: "doc.text.image")
                }
            }
            Button {
                confirmingCalibration = true
            } label: {
                Label {
                    Text("Calibrate label gap", bundle: .module)
                } icon: {
                    Image(systemName: "ruler")
                }
            }
            Button {
                showingDiagnostics = true
            } label: {
                Label {
                    Text("Diagnostics", bundle: .module)
                } icon: {
                    Image(systemName: "waveform.path.ecg")
                }
            }
        } header: {
            Text("Maintenance", bundle: .module)
        }

        Section {
            Button(role: .destructive) {
                Task { await printer.disconnect() }
            } label: {
                Text("Disconnect", bundle: .module)
            }
        }
    }
}

/// A printer found while scanning.
private struct DiscoveredPrinterRow: View {
    let printer: DiscoveredPrinter
    let onConnect: () -> Void

    var body: some View {
        Button(action: onConnect) {
            HStack(spacing: 14) {
                Image(systemName: "printer")
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(printer.name)
                        .font(.body.weight(.medium))
                    Text(
                        printer.modelGuess?.displayName
                            ?? String(localized: "Unrecognised model", bundle: .module)
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                SignalBars(bars: printer.signalBars)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Four bars, filled to the strength of the signal.
struct SignalBars: View {
    let bars: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1 ... 4, id: \.self) { level in
                Capsule()
                    .fill(level <= bars ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .frame(width: 3, height: CGFloat(level) * 3 + 3)
            }
        }
        .accessibilityLabel(Text("Signal strength \(bars) of 4", bundle: .module))
    }
}

/// How much of a model has actually been proven.
struct SupportTierBadge: View {
    let tier: SupportTier

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(colour.opacity(0.16), in: .capsule)
            .foregroundStyle(colour)
    }

    private var title: String {
        switch tier {
        case .verified: String(localized: "Verified", bundle: .module)
        case .communityReported: String(localized: "Reported working", bundle: .module)
        case .untested: String(localized: "Untested", bundle: .module)
        case .unknown: String(localized: "Unrecognised", bundle: .module)
        }
    }

    private var colour: Color {
        switch tier {
        case .verified: .green
        case .communityReported: .accentColor
        case .untested: .orange
        case .unknown: .secondary
        }
    }
}

/// Human names for stock types.
enum LabelTypeName {
    static func of(_ type: LabelType) -> String {
        switch type {
        case .withGaps: String(localized: "Die-cut with gaps", bundle: .module)
        case .black: String(localized: "Black mark", bundle: .module)
        case .continuous: String(localized: "Continuous", bundle: .module)
        case .perforated: String(localized: "Perforated", bundle: .module)
        case .transparent: String(localized: "Transparent", bundle: .module)
        case .pvcTag: String(localized: "PVC tag", bundle: .module)
        case .blackMarkGap: String(localized: "Black mark and gap", bundle: .module)
        case .heatShrinkTube: String(localized: "Heat-shrink tube", bundle: .module)
        case .invalid: String(localized: "Unknown", bundle: .module)
        }
    }
}

/// The connected printer, at a glance.
struct PrinterHeaderCard: View {
    @Environment(PrinterController.self) private var printer

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.regular) {
            HStack(spacing: 14) {
                Image(systemName: "printer.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.tint)

                VStack(alignment: .leading, spacing: 2) {
                    Text(printer.connectedName ?? String(localized: "Printer", bundle: .module))
                        .font(.title3.weight(.semibold))
                    if let heartbeat = printer.heartbeat, heartbeat.isReadyToPrint {
                        Text("Ready", bundle: .module)
                            .font(.subheadline)
                            .foregroundStyle(.green)
                    } else if let problem = printer.readinessProblems.first {
                        Text(PrinterController.alert(for: problem).title)
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    } else {
                        Text("Connected", bundle: .module)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                if let charge = printer.heartbeat?.chargeLevel ?? printer.identity?.chargeLevel {
                    BatteryGauge(level: charge)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
    }
}

/// Battery level, in quarters, as the printer reports it.
struct BatteryGauge: View {
    let level: BatteryChargeLevel

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(level == .empty ? .red : .secondary)
            Text(level.fraction, format: .percent.precision(.fractionLength(0)))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch level {
        case .empty: "battery.0percent"
        case .quarter: "battery.25percent"
        case .half: "battery.50percent"
        case .threeQuarters: "battery.75percent"
        case .full: "battery.100percent"
        }
    }
}

/// The sidebar row summarising the printer.
struct PrinterStatusRow: View {
    @Environment(PrinterController.self) private var printer

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: printer.state.isConnected ? "printer.fill" : "printer")
                .foregroundStyle(printer.state.isConnected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))

            VStack(alignment: .leading, spacing: 1) {
                Text(
                    printer.connectedName
                        ?? String(localized: "No printer", bundle: .module)
                )
                .font(.callout)
                .lineLimit(1)

                Text(statusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let charge = printer.heartbeat?.chargeLevel {
                Text(charge.fraction, format: .percent.precision(.fractionLength(0)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var statusText: String {
        switch printer.state {
        case .disconnected: String(localized: "Tap Printer to connect", bundle: .module)
        case .scanning: String(localized: "Looking…", bundle: .module)
        case let .connecting(name): String(localized: "Connecting to \(name)…", bundle: .module)
        case .connected:
            printer.readinessProblems.isEmpty
                ? String(localized: "Ready", bundle: .module)
                : PrinterController.alert(for: printer.readinessProblems[0]).title
        case let .printing(progress):
            String(localized: "Printing \(progress.page) of \(progress.totalPages)", bundle: .module)
        }
    }
}

/// The bar under the tab bar on iPhone, showing the printer without taking a tab.
struct PrinterAccessoryBar: View {
    @Environment(PrinterController.self) private var printer
    @State private var showsPrinter = false

    var body: some View {
        // The bar names a printer and shows its battery, which invites a tap.
        // Tapping it opens the printer, from whichever tab the user is on.
        Button {
            showsPrinter = true
        } label: {
            content
        }
        .buttonStyle(.plain)
        .contentShape(.rect)
        .accessibilityHint(Text("About this printer", bundle: .module))
        .sheet(isPresented: $showsPrinter) {
            NavigationStack {
                PrinterView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button { showsPrinter = false } label: {
                                Text("Done", bundle: .module)
                            }
                        }
                    }
            }
        }
    }

    private var content: some View {
        HStack(spacing: 10) {
            if case let .printing(progress) = printer.state {
                ProgressView(value: progress.fraction)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                Text("Printing \(progress.page) of \(progress.totalPages)", bundle: .module)
                    .font(.caption)
                    .lineLimit(1)
            } else {
                Image(systemName: printer.state.isConnected ? "printer.fill" : "printer")
                    .foregroundStyle(
                        printer.state.isConnected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)
                    )
                Text(
                    printer.connectedName
                        ?? String(localized: "No printer connected", bundle: .module)
                )
                .font(.caption)
                .lineLimit(1)
            }

            Spacer(minLength: 0)

            if let charge = printer.heartbeat?.chargeLevel {
                BatteryGauge(level: charge)
                    .font(.caption)
            }
        }
        .padding(.horizontal, 16)
    }
}

/// Link quality and protocol details, for reporting a problem.
struct DiagnosticsView: View {
    @Environment(PrinterController.self) private var printer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                LabeledContent {
                    Text(printer.droppedBytes, format: .number).monospacedDigit()
                } label: {
                    Text("Bytes dropped", bundle: .module)
                }
                LabeledContent {
                    Text(printer.corruptPackets, format: .number).monospacedDigit()
                } label: {
                    Text("Corrupt packets", bundle: .module)
                }
            } header: {
                Text("Link quality", bundle: .module)
            } footer: {
                Text(
                    """
                    Counted since connecting. A few are normal over Bluetooth; \
                    a steadily rising count means the printer is too far away.
                    """,
                    bundle: .module
                )
            }

            if let identity = printer.identity {
                Section {
                    LabeledContent {
                        Text(verbatim: identity.modelID.map(String.init) ?? "—").monospacedDigit()
                    } label: {
                        Text("Model identifier", bundle: .module)
                    }
                    LabeledContent {
                        Text(verbatim: identity.protocolVersion.map { "v\($0)" } ?? "—")
                    } label: {
                        Text("Protocol version", bundle: .module)
                    }
                    LabeledContent {
                        Text(
                            printer.model.map {
                                $0.printTaskFamily(protocolVersion: identity.protocolVersion).rawValue
                            } ?? "—"
                        )
                    } label: {
                        Text("Print flow", bundle: .module)
                    }
                    LabeledContent {
                        Text(verbatim: identity.bluetoothAddress ?? "—").font(.callout.monospaced())
                    } label: {
                        Text("Reported address", bundle: .module)
                    }
                    LabeledContent {
                        Text(identity.hardwareVersion ?? "—").monospacedDigit()
                    } label: {
                        Text("Hardware", bundle: .module)
                    }
                } header: {
                    Text("Protocol version", bundle: .module)
                }
            }
        }
        .navigationTitle(Text("Diagnostics", bundle: .module))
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
