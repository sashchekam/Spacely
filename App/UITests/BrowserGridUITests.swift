import XCTest

/// On iPad run in landscape: `scripts/sim.sh uitest BrowserGridUITests -d "iPad Pro 13-inch (M4)"`.
final class BrowserGridUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    @MainActor
    func testColumnsChoiceChangesGrid() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
        }
        let app = XCUIApplication.spacely(route: "browser/videos")
        app.launch()
        XCTAssertTrue(app.buttons["browser.item.preview-video-1"].waitForExistence(timeout: 10))
        XCTAssertEqual(columns(in: app), 3)
        screenshot("browser-grid-3", of: app)

        for (title, count) in [("4 колонки", 4), ("5 колонок", 5), ("3 колонки", 3)] {
            chooseColumns(title, in: app)
            waitUntil("не \(count) колонок") { self.columns(in: app) == count }
            screenshot("browser-grid-\(count)", of: app)
        }
    }

    /// Menu item identifiers don't reach the "More" menu, so items are found by title.
    @MainActor
    private func chooseColumns(_ title: String, in app: XCUIApplication) {
        // iOS 26 exposes the `OverflowBarButtonItem` identifier, iOS 17 only the "еще" label.
        let more = app.navigationBars.buttons.matching(
            NSPredicate(format: "identifier == 'OverflowBarButtonItem' OR label ==[c] 'еще' OR label ==[c] 'ещё'")
        ).firstMatch
        if more.exists {
            more.tap()
        }
        let submenu = app.buttons.matching(
            NSPredicate(format: "identifier == 'browser.columns' OR label == 'Колонки'")
        ).firstMatch
        XCTAssertTrue(submenu.waitForExistence(timeout: 5), "Нет пункта «Колонки»")
        submenu.tap()
        let option = app.buttons[title]
        XCTAssertTrue(option.waitForExistence(timeout: 5), "Нет пункта «\(title)»")
        option.tap()
    }

    @MainActor
    private func columns(in app: XCUIApplication) -> Int {
        let frames = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'browser.item.'"))
            .allElementsBoundByIndex.map(\.frame)
        guard let top = frames.map(\.minY).min() else { return 0 }
        return frames.filter { abs($0.minY - top) < 1 }.count
    }

    @MainActor
    private func waitUntil(_ message: String, timeout: TimeInterval = 5, _ condition: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !condition(), Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.2))
        }
        XCTAssertTrue(condition(), message)
    }
}
