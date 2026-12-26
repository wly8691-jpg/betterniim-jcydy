import XCTest

/// End-to-end tests that drive the real app.
///
/// These cover what unit tests cannot: that the screens actually appear, that
/// the flows connect to each other, and that a design can be made and reach the
/// print sheet. Each test also attaches a screenshot, which is how the
/// project's screenshots are produced — they cannot go stale without a test
/// failing first.
final class BetterNiimUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-uiTesting", "YES"]
        app.launch()
        dismissWelcomeIfPresent()
    }

    override func tearDown() {
        app = nil
    }

    // MARK: - Helpers

    private func dismissWelcomeIfPresent() {
        let start = app.buttons["Get started"]
        if start.waitForExistence(timeout: 8) {
            capture(named: "01-welcome")
            start.tap()
        }
    }

    /// Attach a full-screen screenshot under a stable name.
    private func capture(named name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Move to a tab on iPhone or a sidebar row on iPad and Mac.
    @discardableResult
    private func go(to name: String) -> Bool {
        let tab = app.tabBars.buttons[name]
        if tab.waitForExistence(timeout: 3) {
            tab.tap()
            return true
        }
        let row = app.buttons[name].firstMatch
        if row.waitForExistence(timeout: 3) {
            row.tap()
            return true
        }
        let cell = app.cells.staticTexts[name].firstMatch
        if cell.waitForExistence(timeout: 3) {
            cell.tap()
            return true
        }
        return false
    }

    // MARK: - Tests

    func testLibraryStartsEmptyAndOffersToCreate() {
        XCTAssertTrue(
            app.staticTexts["No labels yet"].waitForExistence(timeout: 6),
            "a fresh install should explain that the library is empty"
        )
        XCTAssertTrue(app.buttons["New label"].firstMatch.exists)
        capture(named: "02-library-empty")
    }

    func testTemplateBrowserShowsCategoriesAndDesigns() {
        XCTAssertTrue(go(to: "Templates"), "the templates section should be reachable")

        XCTAssertTrue(
            app.staticTexts["Name Tags"].waitForExistence(timeout: 8),
            "template categories should be listed"
        )
        XCTAssertTrue(app.staticTexts["Classroom"].exists)
        capture(named: "03-templates")

        // Filtering by category should keep showing designs.
        app.staticTexts["Storage & Bins"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Bin label"].waitForExistence(timeout: 5),
            "filtering to a category should show that category's designs"
        )
        capture(named: "04-templates-filtered")
    }

    func testTemplateSearchNarrowsResults() {
        XCTAssertTrue(go(to: "Templates"))

        let field = app.searchFields["Search templates"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("allergy")

        XCTAssertTrue(
            app.staticTexts["Allergy alert"].waitForExistence(timeout: 5),
            "searching should find the allergy template"
        )
        capture(named: "05-template-search")
    }

    func testUsingATemplateOpensTheEditor() {
        XCTAssertTrue(go(to: "Templates"))

        XCTAssertTrue(app.staticTexts["Name Tags"].waitForExistence(timeout: 8))
        app.staticTexts["Name Tags"].firstMatch.tap()

        let card = app.staticTexts["Name"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()

        XCTAssertTrue(
            app.staticTexts["Details"].waitForExistence(timeout: 5),
            "choosing a template should offer its fields"
        )
        capture(named: "06-template-setup")

        let use = app.buttons["Use template"]
        XCTAssertTrue(use.waitForExistence(timeout: 3))
        use.tap()

        XCTAssertTrue(
            app.buttons["Print"].waitForExistence(timeout: 6),
            "the editor should offer to print"
        )
        capture(named: "07-editor")
    }

    func testEditorCanAddTextAndReachThePrintSheet() {
        XCTAssertTrue(go(to: "My labels"))

        let create = app.buttons["New label"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 6))
        create.tap()

        let add = app.buttons["Add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "the editor should offer to add things")
        add.tap()
        app.buttons["Text"].firstMatch.tap()
        capture(named: "08-editor-with-text")

        let print = app.buttons["Print"].firstMatch
        XCTAssertTrue(print.waitForExistence(timeout: 5))
        print.tap()

        // With no printer connected, the sheet must say so plainly rather than
        // failing or offering a dead button.
        XCTAssertTrue(
            app.staticTexts["No printer connected"].waitForExistence(timeout: 5),
            "the print sheet should explain that no printer is connected"
        )
        capture(named: "09-print-no-printer")
    }

    func testPrinterSectionExplainsHowToConnect() {
        XCTAssertTrue(go(to: "Printer"))

        // In the simulator there is no Bluetooth, so the app must say something
        // useful rather than spinning forever.
        let looking = app.staticTexts["Looking for printers"]
        let unavailable = app.staticTexts["Bluetooth is not available"]
        XCTAssertTrue(
            looking.waitForExistence(timeout: 6) || unavailable.waitForExistence(timeout: 6),
            "the printer screen should say what is happening"
        )
        capture(named: "10-printer")
    }

    func testArtworkBrowserLoadsTheCatalogue() {
        XCTAssertTrue(go(to: "Artwork"))

        let field = app.searchFields["Search artwork"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        capture(named: "11-artwork")

        field.tap()
        field.typeText("star")
        // The grid is drawings, not text, so assert that the search survived and
        // the view still has content rather than looking for a label.
        XCTAssertTrue(app.scrollViews.firstMatch.waitForExistence(timeout: 5))
        capture(named: "12-artwork-search")
    }

    func testSettingsStateWhatIsIncluded() {
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 6))
        settings.tap()

        XCTAssertTrue(
            app.staticTexts["What is in here"].waitForExistence(timeout: 5),
            "settings should list what ships with the app"
        )
        XCTAssertTrue(app.staticTexts["Supported printers"].exists)
        capture(named: "13-settings")

        app.staticTexts["Supported printers"].tap()
        XCTAssertTrue(
            app.staticTexts["Verified"].waitForExistence(timeout: 5),
            "the printer list should show support tiers honestly"
        )
        capture(named: "14-supported-printers")
    }

    func testBatchFlowAcceptsAPastedList() {
        XCTAssertTrue(go(to: "Templates"))

        XCTAssertTrue(app.staticTexts["Name Tags"].waitForExistence(timeout: 8))
        app.staticTexts["Name Tags"].firstMatch.tap()

        let card = app.staticTexts["Name"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        app.buttons["Use template"].tap()

        let more = app.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 6))
        more.tap()
        app.buttons["Print a list"].firstMatch.tap()

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("Amira\nBen\nChen")

        XCTAssertTrue(
            app.staticTexts["Ready to merge"].waitForExistence(timeout: 5),
            "pasting a list should be recognised as merge data"
        )
        capture(named: "15-batch")

        app.buttons["Use this list"].tap()
        XCTAssertTrue(app.buttons["Print"].waitForExistence(timeout: 5))
    }
}
