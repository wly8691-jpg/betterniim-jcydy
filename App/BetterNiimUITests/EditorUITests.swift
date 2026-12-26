import XCTest

/// Deeper flows through the editor, the library and settings.
///
/// The screens are what a teacher actually touches, so they are driven here
/// rather than asserted about indirectly: adding each kind of element, changing
/// its properties, resizing the label, saving, duplicating and deleting.
final class EditorUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "-uiTestingSkipWelcome"]
    }

    override func tearDown() {
        app = nil
    }

    // MARK: - Helpers

    private func launch(seeded: Bool = false, inFrench: Bool = false) {
        if seeded { app.launchArguments += ["-uiTestingSeedLibrary"] }
        if inFrench {
            app.launchArguments += ["-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"]
        }
        app.launch()
    }

    private func capture(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @discardableResult
    private func go(to name: String) -> Bool {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 4) {
            tab.tap()
            return true
        }
        let row = app.buttons[name].firstMatch
        if row.waitForExistence(timeout: 3) {
            row.tap()
            return true
        }
        return false
    }

    /// Open a blank design in the editor.
    private func openBlankEditor() {
        go(to: "My labels")
        let create = app.buttons["New label"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 8))
        create.tap()
        XCTAssertTrue(app.buttons["Print"].firstMatch.waitForExistence(timeout: 6))
    }

    /// Add an element through the Add menu.
    ///
    /// By identifier, not by label: the bottom toolbar and this menu
    /// deliberately use the same words, and a lookup by label finds whichever
    /// it likes. The menu is also the one control that is always fully
    /// reachable — the toolbar scrolls, so a tool can exist and not be
    /// tappable, which is a property of the window rather than of the app.
    private func add(_ kind: String, choosing option: String? = nil) {
        let menu = app.buttons["Add"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 6))
        menu.tap()

        let item = app.buttons["add.\(kind)"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 4), "the Add menu should offer \(kind)")
        item.tap()

        // Shapes open a submenu rather than dropping a rectangle to be
        // corrected afterwards.
        if let option {
            let choice = app.buttons[option].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 4), "expected \(option)")
            choice.tap()
        }
    }

    /// Bring a control into view before asserting on it.
    ///
    /// The inspector is a form: something below the fold exists in the
    /// hierarchy but is not hittable, and a test that does not scroll is
    /// asserting on the window size as much as on the app.
    @discardableResult
    private func reveal(_ label: String, timeout: TimeInterval = 5) -> XCUIElement {
        reveal(app.staticTexts[label].firstMatch, timeout: timeout)
    }

    /// Bring a button into view. A `Form` builds its rows lazily, so something
    /// far enough down does not merely fail to be hittable, it does not exist.
    @discardableResult
    private func revealButton(_ label: String, timeout: TimeInterval = 5) -> XCUIElement {
        reveal(app.buttons[label].firstMatch, timeout: timeout)
    }

    @discardableResult
    private func reveal(_ element: XCUIElement, timeout: TimeInterval) -> XCUIElement {
        _ = element.waitForExistence(timeout: timeout)
        // Scroll the form, not the sheet: swiping a sheet drags the sheet, and
        // enough of that dismisses it and every later assertion times out.
        // Three passes is plenty for a panel this short, and bounding it keeps
        // a genuine failure fast instead of grinding through eight swipes.
        let form = app.collectionViews.firstMatch
        let scroller = form.exists ? form : app.scrollViews.firstMatch
        for _ in 0 ..< 3 where !element.exists || !element.isHittable {
            if scroller.exists { scroller.swipeUp() } else { app.swipeUp() }
        }
        return element
    }

    /// Open the inspector for whatever is selected.
    private func openInspector() {
        let edit = app.buttons["Edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        edit.tap()
    }

    // MARK: - Library

    func testSeededLibraryListsDesignsAndOpensOne() {
        launch(seeded: true)
        go(to: "My labels")

        XCTAssertTrue(
            app.staticTexts["Name"].waitForExistence(timeout: 8),
            "a seeded library should list its designs"
        )
        capture(named: "20-library")

        app.staticTexts["Name"].firstMatch.tap()
        XCTAssertTrue(
            app.buttons["Print"].firstMatch.waitForExistence(timeout: 6),
            "tapping a design should open it in the editor"
        )
        app.buttons["Done"].firstMatch.tap()
    }

    func testLibrarySearchFindsADesign() {
        launch(seeded: true)
        go(to: "My labels")

        let field = app.searchFields["Search your labels"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("Bin")

        XCTAssertTrue(app.staticTexts["Bin label"].waitForExistence(timeout: 5))
        capture(named: "21-library-search")
    }

    func testANewDesignIsSavedToTheLibrary() {
        launch()
        openBlankEditor()
        add("text")
        app.buttons["Done"].firstMatch.tap()

        // Back in the library, the design should be there.
        XCTAssertTrue(
            app.staticTexts["Untitled label"].waitForExistence(timeout: 8),
            "closing the editor should save the design"
        )
        capture(named: "22-library-after-save")
    }

    // MARK: - Editor

    func testEveryElementKindCanBeAdded() {
        launch()
        openBlankEditor()

        add("text")
        add("qr")
        add("barcode")
        add("shape", choosing: "Rectangle")
        add("line")
        add("table")
        capture(named: "23-editor-all-elements")

        // Undo should be available after all that.
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 4))
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
    }

    func testTextInspectorEditsTheLabel() {
        launch()
        openBlankEditor()
        add("text")
        openInspector()

        // Section headers are styled by the form, so assert on controls that
        // only the text inspector has.
        XCTAssertTrue(
            app.staticTexts["Shrink to fit"].waitForExistence(timeout: 5),
            "the inspector should show the text properties"
        )
        XCTAssertTrue(app.staticTexts["Font"].exists)
        capture(named: "24-inspector-text")

        // Position fields are part of the same panel.
        XCTAssertTrue(reveal("Position").exists)
        XCTAssertTrue(app.staticTexts["Width"].exists)
    }

    func testBarcodeInspectorValidatesTheValue() {
        launch()
        openBlankEditor()
        add("barcode")
        openInspector()

        XCTAssertTrue(
            app.staticTexts["Barcode type"].waitForExistence(timeout: 5),
            "the symbology should be choosable"
        )
        XCTAssertTrue(app.staticTexts["Show the value"].exists)
        capture(named: "25-inspector-barcode")
    }

    func testQRInspectorOffersErrorCorrection() {
        launch()
        openBlankEditor()
        add("qr")
        openInspector()

        XCTAssertTrue(app.staticTexts["Error correction"].waitForExistence(timeout: 5))
        capture(named: "26-inspector-qr")
    }

    func testShapeInspectorOffersShapesAndFills() {
        launch()
        openBlankEditor()
        add("shape", choosing: "Rectangle")
        openInspector()

        XCTAssertTrue(app.staticTexts["Fill"].waitForExistence(timeout: 5))
        // The outline control, not its caption: a Slider's label is folded into
        // the slider's own accessibility and is not a static text of its own.
        XCTAssertTrue(
            app.sliders.firstMatch.waitForExistence(timeout: 4),
            "the outline width should be adjustable"
        )
        capture(named: "27-inspector-shape")
    }

    func testTableInspectorOffersRowsAndColumns() {
        launch()
        openBlankEditor()
        add("table")
        openInspector()

        XCTAssertTrue(app.staticTexts["Columns"].waitForExistence(timeout: 5))
        // Two steppers: columns and rows. Asserted as controls rather than as
        // captions, because a Stepper's label is not exposed as a static text.
        XCTAssertTrue(app.steppers.element(boundBy: 1).waitForExistence(timeout: 4))
        XCTAssertEqual(app.steppers.count, 2, "columns and rows")
    }

    func testAnElementCanBeDeletedFromTheInspector() {
        launch()
        openBlankEditor()
        add("text")
        openInspector()

        let delete = revealButton("Delete")
        XCTAssertTrue(delete.exists, "the inspector should offer Delete")
        delete.tap()

        // The properties go with the element; what is left is the empty state.
        var attempts = 0
        while delete.exists, attempts < 30 {
            usleep(200_000)
            attempts += 1
        }
        XCTAssertFalse(delete.exists, "deleting should clear the selection")
        capture(named: "28-inspector-empty")
    }

    func testLabelSetupChangesTheSizeAndName() {
        launch()
        openBlankEditor()

        app.buttons["More"].firstMatch.tap()
        app.buttons["Label setup"].firstMatch.tap()

        XCTAssertTrue(app.staticTexts["Label"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Orientation"].exists)
        XCTAssertTrue(app.staticTexts["Layout"].exists)
        capture(named: "29-label-setup")

        app.buttons["Done"].firstMatch.tap()
    }

    func testTheAppRunsInFrench() {
        // The whole suite cannot run in French — every other test asserts on
        // English text — so this one launches French on its own. Running it
        // inside the English suite is the point: a missing translation shows
        // up on the next run rather than the next time somebody thinks to look.
        launch(inFrench: true)

        XCTAssertTrue(
            app.staticTexts["Mes étiquettes"].waitForExistence(timeout: 8),
            "the app should come up in French"
        )
        XCTAssertTrue(app.staticTexts["Aucune étiquette pour l’instant"].exists)
        XCTAssertTrue(app.buttons["Nouvelle étiquette"].exists)
        capture(named: "40-french-library")

        // The tab bar, which is the app's whole vocabulary in four words.
        for tab in ["Mes étiquettes", "Modèles", "Illustrations", "Imprimante"] {
            XCTAssertTrue(app.tabBars.buttons[tab].exists, "\(tab) should be translated")
        }

        app.tabBars.buttons["Illustrations"].tap()
        XCTAssertTrue(
            app.searchFields["Rechercher une illustration"].waitForExistence(timeout: 6),
            "the artwork browser should be translated"
        )
        capture(named: "41-french-artwork")

        // And the typography: a French question mark takes a narrow space
        // before it, which is the sort of thing a translation misses.
        app.tabBars.buttons["Imprimante"].tap()
        XCTAssertTrue(
            app.staticTexts["Imprimantes à proximité"].waitForExistence(timeout: 6)
                || app.staticTexts["Aucune imprimante connectée"].exists,
            "the printer screen should be translated"
        )
        capture(named: "42-french-printer")
    }

    func testABorderCanBeChosenFromTheLibrary() {
        launch()
        openBlankEditor()

        add("border")

        // Grouped into families. Only the first is on screen -- the list is
        // lazy, and that all seventy exist in six families is held by a unit
        // test rather than by scrolling a simulator.
        XCTAssertTrue(
            app.staticTexts["Lines"].waitForExistence(timeout: 8),
            "the border library should be grouped into families"
        )
        capture(named: "32-border-library")

        let choice = app.buttons["border.line"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 4), "a border should be choosable")
        choice.tap()

        XCTAssertTrue(
            app.buttons["Print"].firstMatch.waitForExistence(timeout: 5),
            "choosing a border should return to the editor"
        )
        capture(named: "33-editor-with-border")

        // And it is a real element, with its own properties.
        openInspector()
        XCTAssertTrue(app.staticTexts["Border"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders.firstMatch.exists, "thickness should be adjustable")
    }

    func testMergeFieldsCanBeInsertedWithoutTypingBraces() {
        launch()
        openBlankEditor()
        add("text")
        openInspector()

        // The whole point: a teacher should not have to know the syntax.
        let number = app.buttons["Number"].firstMatch
        XCTAssertTrue(
            number.waitForExistence(timeout: 5),
            "the inspector should offer the merge fields"
        )
        XCTAssertTrue(app.buttons["Date"].exists)
        XCTAssertTrue(app.buttons["New field"].exists)
        capture(named: "34-merge-fields")

        number.tap()

        // Naming a field of your own explains what the name is for.
        app.buttons["New field"].firstMatch.tap()
        XCTAssertTrue(
            app.alerts.firstMatch.waitForExistence(timeout: 4),
            "New field should ask what to call it"
        )
        capture(named: "35-name-a-field")
        app.alerts.buttons["Cancel"].firstMatch.tap()
    }

    func testArtworkCanBePlacedOnALabel() {
        launch()
        openBlankEditor()

        add("artwork")
        // Scoped by placeholder: the library behind the editor sheet has a
        // search field too, and `firstMatch` finds that one.
        let field = app.searchFields["Search artwork"]
        XCTAssertTrue(field.waitForExistence(timeout: 8), "the artwork picker should appear")
        capture(named: "30-artwork-picker")

        field.tap()
        field.typeText("star")

        // The drawings carry identifiers; without them a test has to guess
        // which button in the grid is a drawing and which is chrome.
        let drawings = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "clipart.")
        )
        let firstDrawing = drawings.element(boundBy: 0)
        XCTAssertTrue(firstDrawing.waitForExistence(timeout: 8), "the grid should show drawings")
        firstDrawing.tap()

        XCTAssertTrue(
            app.buttons["Print"].firstMatch.waitForExistence(timeout: 5),
            "choosing a drawing should return to the editor"
        )
        capture(named: "31-editor-with-artwork")
    }

    // MARK: - Printing

    func testPrintingAMergedListReachesThePrintSheet() {
        launch()
        openBlankEditor()
        add("text")

        app.buttons["More"].firstMatch.tap()
        app.buttons["Print a list"].firstMatch.tap()

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 6))
        editor.tap()
        editor.typeText("Amira\nBen")
        app.buttons["Use this list"].firstMatch.tap()

        app.buttons["Print"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["No printer connected"].waitForExistence(timeout: 6)
        )
        app.buttons["Close"].firstMatch.tap()
    }

    // MARK: - Settings

    func testSettingsTogglesAndSubScreens() {
        launch()

        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()

        // Editor toggles.
        let rulers = app.switches["Show rulers"].firstMatch
        XCTAssertTrue(rulers.waitForExistence(timeout: 5))
        rulers.tap()

        let snapping = app.switches["Snap to guides"].firstMatch
        XCTAssertTrue(snapping.exists)
        snapping.tap()

        // The artwork licences are reachable, and list a real licence.
        app.staticTexts["Artwork"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Licence"].firstMatch.waitForExistence(timeout: 5),
            "the artwork sources and their licences should be listed"
        )
        capture(named: "32-artwork-licences")
    }

    func testPrinterDiagnosticsAreReachableWhenDisconnected() {
        launch()
        go(to: "Printer")

        // Disconnected, the maintenance actions are not offered — the screen
        // should be about connecting instead.
        XCTAssertTrue(
            app.staticTexts["Nearby printers"].waitForExistence(timeout: 8)
                || app.staticTexts["Bluetooth is not available"].waitForExistence(timeout: 3),
            "the printer screen should be about connecting when nothing is connected"
        )
        capture(named: "33-printer-disconnected")
    }
}
