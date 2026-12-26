import LabelKit
import NiimbotKit
import StencilKit
import SwiftUI

/// App settings, and the honest small print.
struct SettingsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(PrinterController.self) private var printer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            @Bindable var appModel = appModel

            Form {
                Section {
                    LabelSizePicker(size: $appModel.defaultLabelSize, model: printer.model)
                    FontPickerLink(
                        selection: Binding(
                            get: { appModel.defaultFontIdentifier },
                            set: { appModel.defaultFontIdentifier = $0 ?? FontCatalog.defaultFontIdentifier }
                        ),
                        title: "Default font",
                        offersLabelDefault: false
                    )
                } header: {
                    Text("New labels", bundle: .module)
                }

                Section {
                    Toggle(isOn: $appModel.showsRulers) {
                        Text("Show rulers", bundle: .module)
                    }
                    Toggle(isOn: $appModel.snapsToGuides) {
                        Text("Snap to guides", bundle: .module)
                    }
                } header: {
                    Text("Editor", bundle: .module)
                }

                Section {
                    Toggle(isOn: $appModel.cloudSyncEnabled) {
                        Text("Sync with iCloud", bundle: .module)
                    }
                } header: {
                    Text("Your labels", bundle: .module)
                } footer: {
                    Text(
                        """
                        Your designs sync through your own iCloud account and go \
                        nowhere else. With this off, they stay on this device \
                        only. Either way, BetterNiim has no account and no server.

                        Changing this takes effect next time you open the app.
                        """,
                        bundle: .module
                    )
                }

                Section {
                    NavigationLink {
                        ArtworkLicencesView()
                    } label: {
                        LabeledContent {
                            Text(appModel.clipart.count, format: .number).monospacedDigit()
                        } label: {
                            Text("Artwork", bundle: .module)
                        }
                    }
                    NavigationLink {
                        SupportedPrintersView()
                    } label: {
                        LabeledContent {
                            Text(PrinterModelRegistry.shared.models.count, format: .number).monospacedDigit()
                        } label: {
                            Text("Supported printers", bundle: .module)
                        }
                    }
                    LabeledContent {
                        Text(appModel.templates.count, format: .number).monospacedDigit()
                    } label: {
                        Text("Templates", bundle: .module)
                    }
                } header: {
                    Text("What is in here", bundle: .module)
                }

                Section {
                    Text(
                        """
                        BetterNiim is free, and always will be. Every template, \
                        every drawing and every feature is included. There is no \
                        purchase, no subscription and no account.
                        """,
                        bundle: .module
                    )
                    .font(.callout)

                    Link(destination: URL(string: "https://github.com/slop-place/betterniim")!) {
                        Label {
                            Text("Source code", bundle: .module)
                        } icon: {
                            Image(systemName: "chevron.left.forwardslash.chevron.right")
                        }
                    }
                    Link(
                        destination: URL(string: "https://github.com/slop-place/betterniim/issues")!
                    ) {
                        Label {
                            Text("Report a problem", bundle: .module)
                        } icon: {
                            Image(systemName: "exclamationmark.bubble")
                        }
                    }
                } header: {
                    Text("About", bundle: .module)
                } footer: {
                    Text(
                        """
                        BetterNiim is not made by, or connected to, NIIMBOT. \
                        Licensed under the Source First License 1.1.
                        """,
                        bundle: .module
                    )
                }
            }
            .formStyle(.grouped)
            .navigationTitle(Text("Settings", bundle: .module))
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

}

/// Which printers work, and how much of that has been proven.
struct SupportedPrintersView: View {
    @State private var searchText = ""

    private var registry: PrinterModelRegistry { .shared }

    var body: some View {
        List {
            Section {
                Text(
                    """
                    Every printer here prints through the same code. The tier \
                    says how much of that has been checked on real hardware, not \
                    how much of it exists.
                    """,
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }

            ForEach(tiers, id: \.0) { tier, models in
                Section {
                    ForEach(models, id: \.model) { model in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.displayName)
                                Text(
                                    "\(model.printheadPixels) dots · \(model.dpi) dpi · "
                                        + formattedMillimetres(model.printableWidthMM)
                                )
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                } header: {
                    HStack {
                        SupportTierBadge(tier: tier)
                        Text(models.count, format: .number)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(Text("Supported printers", bundle: .module))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(text: $searchText, prompt: Text("Search printers", bundle: .module))
    }

    private var tiers: [(SupportTier, [PrinterModelInfo])] {
        let matching = searchText.isEmpty
            ? registry.models
            : registry.models.filter {
                $0.displayName.localizedCaseInsensitiveContains(searchText)
            }
        return [SupportTier.verified, .communityReported, .untested].compactMap { tier in
            let models = matching.filter { $0.supportTier == tier }
            return models.isEmpty ? nil : (tier, models)
        }
    }
}

/// The first thing a new user sees.
struct WelcomeView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Design.Spacing.section) {
            Spacer()

            VStack(spacing: Design.Spacing.regular) {
                Image(systemName: "printer.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)

                Text("BetterNiim", bundle: .module)
                    .font(.largeTitle.weight(.bold))

                Text("Labels for your classroom, free and complete.", bundle: .module)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: Design.Spacing.loose) {
                WelcomePoint(
                    symbol: "rectangle.grid.2x2",
                    title: String(localized: "Start from a template", bundle: .module),
                    detail: String(
                        localized: "Name tags, bin labels, book spines and more, ready to print.",
                        bundle: .module
                    )
                )
                WelcomePoint(
                    symbol: "list.bullet.rectangle",
                    title: String(localized: "Print a whole class at once", bundle: .module),
                    detail: String(
                        localized: "Paste a list of names and get one label each.",
                        bundle: .module
                    )
                )
                WelcomePoint(
                    symbol: "lock.open",
                    title: String(localized: "Nothing is held back", bundle: .module),
                    detail: String(
                        localized: "No purchase, no subscription, no account.",
                        bundle: .module
                    )
                )
            }
            .frame(maxWidth: 420)

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("Get started", bundle: .module)
                    .frame(maxWidth: 320)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .interactiveDismissDisabled(false)
    }
}

private struct WelcomePoint: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
