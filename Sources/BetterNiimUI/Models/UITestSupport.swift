import Foundation
import LabelKit
import StencilKit
import SwiftData

/// Deterministic state for the UI tests.
///
/// The UI tests drive the real app, so they need the app to start somewhere
/// known. Rather than reaching into internals from the test bundle — which
/// would mean shipping test hooks all through the views — the app reads a
/// couple of launch arguments here and nowhere else.
///
/// None of this runs in a normal launch.
public enum UITestSupport {
    /// Whether this process was launched by the UI tests.
    public static var isRunningUITests: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTesting")
    }

    /// Whether the library should start with some designs in it.
    public static var wantsSeededLibrary: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTestingSeedLibrary")
    }

    /// Whether the welcome screen should be skipped.
    public static var skipsWelcome: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTestingSkipWelcome")
    }

    /// Put the store into the state the run asked for.
    @MainActor
    public static func prepare(container: ModelContainer) {
        guard isRunningUITests else { return }

        let context = ModelContext(container)
        // Always start clean: a store left over from a previous run would make
        // assertions about the library depend on test order.
        try? context.delete(model: SavedLabel.self)
        try? context.delete(model: SavedPrinter.self)

        guard wantsSeededLibrary else {
            try? context.save()
            return
        }

        for template in [
            "name.simple", "class.tableNumber", "storage.bin", "org.assetTag",
        ] {
            guard let design = TemplateLibrary.shared.template(id: template) else { continue }
            var document = design.makePreview()
            document.name = design.name
            context.insert(SavedLabel(document: document))
        }
        try? context.save()
    }
}
