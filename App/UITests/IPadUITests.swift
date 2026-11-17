import XCTest

/// iPad в альбомной ориентации: три колонки, шторка сжатия — в правой колонке и следует за выбором в списке.
/// На iPhone тесты пропускаются: `scripts/sim.sh uitest IPadUITests -d "iPad Pro 13-inch (M4)"`.
final class IPadUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "Только для iPad")
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    func testCompressionPanelFollowsSelection() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication.spacely(route: "browser/videos")
        app.launch()

        let compress = app.buttons["browser.compress"]
        XCTAssertTrue(compress.waitForExistence(timeout: 10))
        app.buttons["browser.item.preview-video-2"].tap()
        XCTAssertTrue(app.waitUntilEnabled(compress))
        screenshot("ipad-01-browser", of: app)

        compress.tap()
        let start = app.buttons["compressionSetup.start"]
        XCTAssertTrue(app.waitUntilEnabled(start))
        // Кнопка списка уступает место кнопке панели — ↩ не двоится.
        XCTAssertFalse(compress.exists)
        let before = start.label

        app.buttons["browser.item.preview-video-1"].tap()
        let changed = NSPredicate(format: "label != %@", before)
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: changed, object: start)], timeout: 5),
            .completed, "Панель не заметила выбор: \(start.label)")
        screenshot("ipad-02-panel", of: app)

        app.buttons["compressionSetup.cancel"].tap()
        XCTAssertTrue(compress.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSidebarAndSettings() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication.spacely(route: "settings")
        app.launch()
        XCTAssertTrue(app.staticTexts["overview.freeable"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["settings.removesLocation"].waitForExistence(timeout: 5))
        screenshot("ipad-03-settings", of: app)
    }
}
