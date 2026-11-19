import XCTest

/// Analytics in the debug menu (mocks: no Firebase, events reach only the journal).
final class AnalyticsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTestEventReachesJournal() {
        let app = XCUIApplication.spacely(route: "debug")
        app.launch()
        let send = app.buttons["debugMenu.analytics.sendTest"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        // The section is below the build and remote config.
        if !send.isHittable {
            app.swipeUp()
        }
        let collecting = app.descendants(matching: .any)["debugMenu.analytics.collecting"]
        XCTAssertEqual(collecting.label.contains("Выключена"), true, collecting.label)
        send.tap()
        send.tap()
        screenshot("analytics-section", of: app)

        app.buttons["debugMenu.analytics.journal"].tap()
        let event = app.staticTexts["analytics.event.debug_test"].firstMatch
        XCTAssertTrue(event.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "analytics.event.debug_test").count, 2)
        XCTAssertTrue(app.staticTexts["debug_number: 2"].exists)
        screenshot("analytics-journal", of: app)
    }

    /// The journal opens by route; the setting is in the app settings.
    @MainActor
    func testJournalRouteAndSettingsToggle() {
        let app = XCUIApplication.spacely(route: "debug/analytics")
        app.launch()
        XCTAssertTrue(app.staticTexts["Событий пока нет"].waitForExistence(timeout: 5))

        let settings = XCUIApplication.spacely(route: "settings")
        settings.launch()
        let toggle = settings.switches["settings.sharesAnalytics"]
        for _ in 0..<5 where !toggle.isHittable {
            settings.swipeUp()
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        screenshot("analytics-setting", of: settings)
    }
}
