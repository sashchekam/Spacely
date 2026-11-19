import XCTest

final class DebugMenuUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testShakeOpensDebugMenu() {
        let app = XCUIApplication.spacely()
        app.launch()
        XCTAssertTrue(app.staticTexts["overview.freeable"].waitForExistence(timeout: 5))

        shakeDevice()
        let version = app.descendants(matching: .any)["debugMenu.version"]
        XCTAssertTrue(version.waitForExistence(timeout: 5), "Встряска не открыла меню отладки")
        XCTAssertTrue(app.descendants(matching: .any)["debugMenu.bundleID"].exists)
        screenshot("debug-menu", of: app)

        app.buttons["debugMenu.close"].tap()
        XCTAssertTrue(version.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["overview.freeable"].exists)
    }

    /// The menu opens over a sheet and closing it leaves the sheet in place.
    @MainActor
    func testShakeOverSheetKeepsSheet() {
        let app = XCUIApplication.spacely(route: "progress")
        app.launch()
        let done = app.buttons["compressionRun.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))

        shakeDevice()
        let version = app.descendants(matching: .any)["debugMenu.version"]
        XCTAssertTrue(version.waitForExistence(timeout: 5), "Встряска не открыла меню отладки над шторкой")
        screenshot("debug-menu-over-sheet", of: app)

        app.buttons["debugMenu.close"].tap()
        XCTAssertTrue(version.waitForNonExistence(timeout: 5))
        XCTAssertTrue(done.exists)
    }

    /// What Simulator's Device → Shake posts; the test runner shares the simulator's notification center.
    private func shakeDevice() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("com.apple.UIKit.SimulatorShake" as CFString),
            nil, nil, true)
    }
}
