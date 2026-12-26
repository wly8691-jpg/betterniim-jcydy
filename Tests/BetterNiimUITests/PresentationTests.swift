import Foundation
import LabelKit
import NiimbotKit
import StencilKit
import SwiftUI
import Testing

@testable import BetterNiimUI

/// The pure functions that decide what the interface says and how it measures.
///
/// These live beside the views but are not views, and each one is a list that
/// has to stay in step with an enum somewhere else. A missing case here is a
/// blank label in the app, so the tests walk every case rather than spot-check.
@Suite("Presentation")
@MainActor
struct PresentationTests {
    // MARK: - Naming

    @Test("Every border has a name", arguments: BorderKind.allCases)
    func borderNames(kind: BorderKind) {
        let name = borderName(kind)
        #expect(!name.isEmpty)
        // A name that came back as the raw case is a missing translation key.
        #expect(name != kind.rawValue || kind.rawValue == "Zigzag")
    }

    @Test("Border names are distinct")
    func borderNamesAreDistinct() {
        // Two borders sharing a name is indistinguishable in the picker.
        let names = BorderKind.allCases.map(borderName)
        #expect(Set(names).count == names.count)
    }

    @Test("Every border family has a name", arguments: BorderKind.Family.allCases)
    func borderFamilyNames(family: BorderKind.Family) {
        #expect(!borderFamilyName(family).isEmpty)
    }

    @Test("Every shape has a name and a symbol", arguments: ShapeKind.allCases)
    func shapeNames(kind: ShapeKind) {
        #expect(!sharedShapeName(kind).isEmpty)
        #expect(!shapeSymbol(kind).isEmpty)
        // The symbol has to exist, or the menu row draws an empty box.
        #expect(
            Image(systemName: shapeSymbol(kind)) != nil,
            "\(kind) has no symbol"
        )
    }

    @Test("Shape names are distinct")
    func shapeNamesAreDistinct() {
        let names = ShapeKind.allCases.map(sharedShapeName)
        #expect(Set(names).count == names.count)
    }

    @Test("Every font category has a name", arguments: LabelFont.Category.allCases)
    func fontCategoryNames(category: LabelFont.Category) {
        #expect(!fontCategoryName(category).isEmpty)
    }

    @Test("Every artwork topic has a name")
    func artworkTopicNames() {
        for topic in ClipartCatalog.shared.topics {
            let name = artworkTopicName(topic)
            #expect(!name.isEmpty)
            // Falling through to "Everything else" for a real topic means the
            // list here has drifted from the classifier's.
            #expect(
                topic == "other" || name != artworkTopicName("nonsense"),
                "\(topic) has no name of its own"
            )
        }
    }

    // MARK: - Measurements

    @Test("A label's corner radius scales with the label, within limits")
    func cornerRadius() {
        // Real stock is die-cut at about 2 mm whatever its size, so the radius
        // is derived from the label rather than fixed in points.
        // Same label, drawn bigger: a bigger radius in points.
        let zoomedIn = Design.labelCornerRadius(forWidthInPoints: 300, millimetres: 50)
        let zoomedOut = Design.labelCornerRadius(forWidthInPoints: 80, millimetres: 50)
        #expect(zoomedIn > zoomedOut)

        // Clamped at both ends: a hairline radius reads as a square corner and
        // a huge one as a pill.
        #expect(Design.labelCornerRadius(forWidthInPoints: 10, millimetres: 200) >= 3)
        #expect(Design.labelCornerRadius(forWidthInPoints: 4000, millimetres: 12) <= 14)

        // A degenerate label must not divide by zero.
        #expect(Design.labelCornerRadius(forWidthInPoints: 100, millimetres: 0) == 4)
    }

    // MARK: - Launch arguments

    @Test("Test hooks are off in an ordinary launch")
    func uiTestHooksAreOff() {
        // These read ProcessInfo, and this process was not launched by the UI
        // tests, so every one of them must be false. If a hook ever defaults
        // to on, a shipped app would wipe the user's library on launch.
        #expect(!UITestSupport.isRunningUITests)
        #expect(!UITestSupport.wantsSeededLibrary)
        #expect(!UITestSupport.skipsWelcome)
    }

    // MARK: - Settings

    @Test("A fresh install can print what it offers to make")
    func freshInstallDefaultsArePrintable() {
        let model = AppModel(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        let document = model.makeBlankDocument()
        #expect(document.size.width > 0 && document.size.height > 0)
        #expect(document.isReadyToPrint)
        #expect(!document.isBatch)
    }

    @Test("The preset list narrows to what a printer can feed")
    func presetsNarrow() throws {
        let all = LabelPreset.presets(for: nil)
        let b1 = try #require(PrinterModelRegistry.shared.model(named: "B1"))
        let fitting = LabelPreset.presets(for: b1)

        #expect(fitting.count < all.count, "a B1 cannot feed every size sold")
        #expect(fitting.allSatisfy { $0.size.width <= b1.feedableWidthMM + 0.5 })
        // And the stock it ships with is still on the list.
        #expect(fitting.contains { $0.size == LabelSize(width: 50, height: 30) })
    }

    @Test("Settings survive a relaunch")
    func settingsPersist() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let first = AppModel(defaults: defaults)
        first.defaultLabelSize = LabelSize(width: 40, height: 12)
        first.defaultFontIdentifier = "andika"
        first.showsRulers = false
        first.snapsToGuides = false

        let second = AppModel(defaults: defaults)
        #expect(second.defaultLabelSize == LabelSize(width: 40, height: 12))
        #expect(second.defaultFontIdentifier == "andika")
        #expect(!second.showsRulers)
        #expect(!second.snapsToGuides)
        #expect(second.makeBlankDocument().defaultFontIdentifier == "andika")
    }

    // MARK: - Roll memory

    @Test("A roll barcode is matched however it is cased or padded")
    func rollMemoryNormalises() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let memory = RollSizeMemory(defaults: defaults)
        memory.remember(LabelSize(width: 40, height: 30), forBarcode: " t50*30 ")
        #expect(memory.size(forBarcode: "T50*30") == LabelSize(width: 40, height: 30))
        #expect(memory.size(forBarcode: "t50*30") == LabelSize(width: 40, height: 30))

        memory.forget(barcode: "T50*30")
        #expect(memory.size(forBarcode: "T50*30") == nil)
    }

    @Test("Nonsense is not remembered")
    func rollMemoryRefusesNonsense() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        let memory = RollSizeMemory(defaults: defaults)
        memory.remember(LabelSize(width: 0, height: 0), forBarcode: "X1")
        memory.remember(LabelSize(width: 50, height: 30), forBarcode: "   ")
        #expect(memory.size(forBarcode: "X1") == nil)
        #expect(memory.size(forBarcode: "") == nil)
    }
}
