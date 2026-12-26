import LabelKit
import StencilKit
import SwiftData
import SwiftUI

/// The app's scene, and the one place the store and controllers are created.
public struct BetterNiimScene: Scene {
    @State private var appModel = AppModel()
    @State private var printer = PrinterController()
    private let container: ModelContainer

    public init() {
        // Under UI test the store is in memory and seeded, so a run starts from
        // the same place every time and cannot leave anything behind on the
        // machine it ran on.
        if UITestSupport.isRunningUITests {
            container = LabelStore.makeContainerOrFallback(cloudSyncEnabled: false)
            UITestSupport.prepare(container: container)
        } else {
            let syncEnabled = UserDefaults.standard.bool(forKey: AppModel.Keys.cloudSync)
            container = LabelStore.makeContainerOrFallback(cloudSyncEnabled: syncEnabled)
        }
    }

    public var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appModel)
                .environment(printer)
        }
        .modelContainer(container)
        #if os(macOS)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(String(localized: "New label", bundle: .module)) {
                    NotificationCenter.default.post(name: .betterNiimNewLabel, object: nil)
                }
                .keyboardShortcut("n")
            }
        }
        #endif
    }
}

extension Notification.Name {
    static let betterNiimNewLabel = Notification.Name("place.slop.betterniim.newLabel")
}

/// Which section of the app is showing.
enum AppSection: String, Hashable, CaseIterable, Identifiable {
    case labels
    case templates
    case artwork
    case printer

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .labels: LocalizedStringResource("My labels", bundle: .atURL(Bundle.module.bundleURL))
        case .templates: LocalizedStringResource("Templates", bundle: .atURL(Bundle.module.bundleURL))
        case .artwork: LocalizedStringResource("Artwork", bundle: .atURL(Bundle.module.bundleURL))
        case .printer: LocalizedStringResource("Printer", bundle: .atURL(Bundle.module.bundleURL))
        }
    }

    var symbol: String {
        switch self {
        case .labels: "square.stack"
        case .templates: "rectangle.grid.2x2"
        case .artwork: "sparkles"
        case .printer: "printer"
        }
    }
}

/// The root layout: a sidebar where there is room, tabs where there is not.
struct RootView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(PrinterController.self) private var printer
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var section: AppSection = .labels
    @State private var editing: EditorRequest?
    @State private var showsSettings = false

    var body: some View {
        Group {
            #if os(macOS)
            splitLayout
            #else
            if sizeClass == .regular {
                splitLayout
            } else {
                tabLayout
            }
            #endif
        }
        .tint(.accentColor)
        .sheet(item: $editing) { request in
            EditorView(request: request)
                .environment(appModel)
                .environment(printer)
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView()
                .environment(appModel)
                .environment(printer)
        }
        .sheet(isPresented: Binding(
            get: { appModel.needsWelcome },
            set: { if !$0 { appModel.needsWelcome = false } }
        )) {
            WelcomeView()
                .environment(appModel)
        }
        .alert(item: Binding(
            get: { printer.alert },
            set: { printer.alert = $0 }
        )) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK", bundle: .module))
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: .betterNiimNewLabel)) { _ in
            editing = EditorRequest(document: appModel.makeBlankDocument(
                        detected: printer.detectedLabelSize ?? printer.defaultStockSize,
                        printableWidthMM: printer.printableWidthMM
                    ))
        }
    }

    // MARK: - Layouts

    private var splitLayout: some View {
        NavigationSplitView {
            // The sidebar takes an optional selection on iOS; the tab view takes
            // a plain one. One state property serves both, mapped here.
            List(selection: Binding(
                get: { Optional(section) },
                set: { if let value = $0 { section = value } }
            )) {
                Section {
                    ForEach(AppSection.allCases) { item in
                        Label {
                            Text(item.title)
                        } icon: {
                            Image(systemName: item.symbol)
                        }
                        .tag(item)
                    }
                }

                Section {
                    PrinterStatusRow()
                } header: {
                    Text("Printer", bundle: .module)
                }
            }
            .navigationTitle("BetterNiim")
            .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
            .toolbar {
                ToolbarItem {
                    Button {
                        showsSettings = true
                    } label: {
                        Label {
                            Text("Settings", bundle: .module)
                        } icon: {
                            Image(systemName: "gearshape")
                        }
                    }
                }
            }
        } detail: {
            NavigationStack {
                detail
            }
        }
    }

    private var tabLayout: some View {
        TabView(selection: $section) {
            ForEach(AppSection.allCases) { item in
                Tab(value: item) {
                    NavigationStack {
                        content(for: item)
                            .toolbar {
                                ToolbarItem(placement: .primaryAction) {
                                    Button {
                                        showsSettings = true
                                    } label: {
                                        Label {
                                            Text("Settings", bundle: .module)
                                        } icon: {
                                            Image(systemName: "gearshape")
                                        }
                                    }
                                }
                            }
                    }
                } label: {
                    Label {
                        Text(item.title)
                    } icon: {
                        Image(systemName: item.symbol)
                    }
                }
            }
        }
        // The tab bar gets out of the way while browsing a long grid of
        // templates, and comes back the moment the user scrolls up. Both of
        // these are iOS-only; the Mac uses the sidebar layout instead.
        #if os(iOS)
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            PrinterAccessoryBar()
        }
        #endif
    }

    @ViewBuilder
    private var detail: some View {
        content(for: section)
    }

    @ViewBuilder
    private func content(for section: AppSection) -> some View {
        switch section {
        case .labels:
            LibraryView(onEdit: { editing = $0 })
        case .templates:
            TemplateBrowserView(onUse: { editing = $0 })
        case .artwork:
            ArtworkBrowserView()
        case .printer:
            PrinterView()
        }
    }
}

/// What the editor was opened with.
struct EditorRequest: Identifiable {
    let id = UUID()
    var document: LabelDocument
    /// The library row to write back to, if this design is already saved.
    var savedLabelID: UUID?
}
