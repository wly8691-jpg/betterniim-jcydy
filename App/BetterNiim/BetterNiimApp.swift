import BetterNiimUI
import SwiftUI

/// The application shell.
///
/// Deliberately almost empty: everything the app does lives in the
/// `BetterNiimUI` package, which can be built and tested without a simulator.
@main
struct BetterNiimApp: App {
    var body: some Scene {
        BetterNiimScene()
    }
}
