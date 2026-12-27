import XCTest

/// Smoke tests for the hints screen. They use the live sites, so they accept either outcome of a
/// load (cards, or a status message) and check that the screen stays usable in both.
final class NytcHintsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
    }

    /// Cards expose "<Color> hint from <Source>: …" (or "<Color> hint from <Source> withheld: …") as their accessibility label.
    private func card(_ color: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "\(color) hint"))
            .firstMatch
    }

    private var status: XCUIElement { app.staticTexts["statusLabel"] }

    /// Waits for a load to finish: either the first card or the status message appears.
    private func waitForLoad(timeout: TimeInterval = 30, file: StaticString = #filePath, line: UInt = #line) {
        let finished = NSPredicate { [self] _, _ in card("Yellow").exists || status.exists }
        let expectation = XCTNSPredicateExpectation(predicate: finished, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "Neither hint cards nor a status message appeared", file: file, line: line)
    }

    func testShowsTitleAndControls() {
        XCTAssertTrue(app.navigationBars["Connections Hints"].waitForExistence(timeout: 5))
        for color in ["Yellow", "Green", "Blue", "Purple"] {
            XCTAssertTrue(app.buttons["tab-\(color.lowercased())"].exists, "Missing \(color) tab")
        }
        XCTAssertTrue(app.datePickers.firstMatch.exists)
    }

    func testYellowIsSelectedByDefault() {
        XCTAssertTrue(app.buttons["tab-yellow"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tab-yellow"].isSelected)
        XCTAssertFalse(app.buttons["tab-green"].isSelected)
    }

    func testLoadShowsCardsOrAStatusMessage() {
        waitForLoad()
        if status.exists {
            XCTAssertFalse(status.label.isEmpty)
            XCTAssertFalse(card("Yellow").exists, "Cards and an error shouldn't show together")
        } else {
            XCTAssertTrue(card("Yellow").exists, "Missing Yellow card")
        }
    }

    func testSwitchingTabsSelectsEachColorAndShowsItsCards() {
        waitForLoad()
        for color in ["Green", "Blue", "Purple", "Yellow"] {
            let tab = app.buttons["tab-\(color.lowercased())"]
            XCTAssertTrue(tab.waitForExistence(timeout: 5))
            tab.tap()
            XCTAssertTrue(tab.isSelected, "\(color) should be selected after tapping")
            if !status.exists {
                XCTAssertTrue(card(color).waitForExistence(timeout: 5), "Missing \(color) card")
            }
        }
    }

    /// Nerdschalk's hints are all withheld, so its card offers "Show hint anyway". Revealing swaps the
    /// placeholder for the hint and removes the button.
    func testShowHintAnywayRevealsAWithheldHint() {
        waitForLoad()
        let reveal = app.buttons["revealHint"].firstMatch
        guard reveal.waitForExistence(timeout: 20) else {
            // The site was unavailable, so there was no withheld card to try.
            XCTAssertTrue(status.exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'unavailable' OR label CONTAINS 'Couldn'")).count > 0,
                          "Neither a reveal button nor an error was shown")
            return
        }
        let withheld = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'withheld'")).firstMatch
        XCTAssertTrue(withheld.exists, "The withheld card should say it is withheld")
        reveal.tap()
        XCTAssertFalse(app.buttons["revealHint"].firstMatch.waitForExistence(timeout: 3), "Button should go away once revealed")
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'withheld'")).firstMatch.exists)
    }
}
