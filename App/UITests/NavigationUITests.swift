import XCTest

/// Сквозные проверки навигации. Элементы ищутся по `accessibilityIdentifier`
/// (формат `<экран>.<элемент>`, например `browser.compress`).
final class NavigationUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testCompressionFlowFromOverview() {
        let app = XCUIApplication.spacely()
        app.launch()

        app.buttons["overview.category.videos"].tap()
        XCTAssertTrue(app.buttons["browser.compress"].waitForExistence(timeout: 5))
        screenshot("01-browser", of: app)

        app.buttons["browser.compress"].tap()
        XCTAssertTrue(app.buttons["compressionSetup.start"].waitForExistence(timeout: 5))
        screenshot("02-setup", of: app)

        app.buttons["compressionSetup.start"].tap()
        XCTAssertTrue(app.buttons["compressionRun.done"].waitForExistence(timeout: 5))
        screenshot("03-run", of: app)

        app.buttons["compressionRun.done"].tap()
        XCTAssertTrue(app.buttons["browser.compress"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLaunchRouteOpensScreenDirectly() {
        let app = XCUIApplication.spacely(route: "settings")
        app.launch()
        XCTAssertTrue(app.navigationBars.staticTexts["Настройки"].waitForExistence(timeout: 5))
        screenshot("settings", of: app)
    }
}
