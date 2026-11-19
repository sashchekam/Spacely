import XCTest

/// Remote config overrides in the debug menu (mocks: no Firebase, overrides in memory).
final class RemoteConfigUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testBoolOverrideAppliesAtOnce() {
        let app = XCUIApplication.spacely(route: "debug/remote-config?key=demo_enabled")
        app.launch()
        let current = app.descendants(matching: .any)["remoteConfigKey.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertEqual(current.value as? String, "false")

        app.segmentedControls["remoteConfigKey.bool"].buttons["true"].tap()
        waitForValue(of: current, "true")
        screenshot("remote-config-bool", of: app)

        // The overview's navigation bar stays under the sheet, so the back button is found by its label (the list's
        // title): iOS 26 also names it `BackButton`, iOS 17 doesn't.
        app.navigationBars.buttons["Remote Config"].tap()
        let row = app.buttons["remoteConfig.key.demo_enabled"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "true")

        row.tap()
        app.segmentedControls["remoteConfigKey.bool"].buttons["Нет"].tap()
        waitForValue(of: current, "false")
    }

    /// `-SpacelyRemoteConfig` shows up as an override; an invalid value isn't applied.
    @MainActor
    func testLaunchOverrideAndInvalidValue() {
        let app = XCUIApplication.spacely(route: "debug/remote-config", remoteConfig: #"{"demo_limit": 3}"#)
        app.launch()
        let row = app.buttons["remoteConfig.key.demo_limit"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "3")
        screenshot("remote-config-list", of: app)

        row.tap()
        let current = app.descendants(matching: .any)["remoteConfigKey.current"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        let draft = app.textFields["remoteConfigKey.draft"]
        draft.tap()
        draft.typeText("x")
        app.buttons["remoteConfigKey.apply"].tap()
        let error = app.staticTexts["remoteConfigKey.error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5), "Нет ошибки для «3x»")
        XCTAssertEqual(current.value as? String, "3")

        // Editing clears the error; a valid value applies.
        draft.typeText(XCUIKeyboardKey.delete.rawValue + "5")
        XCTAssertTrue(error.waitForNonExistence(timeout: 5))
        app.buttons["remoteConfigKey.apply"].tap()
        waitForValue(of: current, "35")
    }

    @MainActor
    private func waitForValue(of element: XCUIElement, _ value: String, timeout: TimeInterval = 5) {
        let predicate = NSPredicate(format: "value == %@", value)
        let result = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout)
        XCTAssertEqual(result, .completed, "Ожидалось «\(value)», на экране: «\(element.value ?? "nil")»")
    }
}
