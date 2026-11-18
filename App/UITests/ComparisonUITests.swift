import XCTest

final class ComparisonUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testCompareFromBrowserMovesDividerAndZooms() {
        let app = XCUIApplication.spacely(route: "browser/videos")
        app.launch()

        let item = app.descendants(matching: .any)["browser.item.preview-video-1"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.press(forDuration: 1)
        let compare = app.buttons["Сравнить"]
        XCTAssertTrue(compare.waitForExistence(timeout: 5))
        compare.tap()

        let canvas = app.descendants(matching: .any)["comparison.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertTrue(app.sliders["comparison.time"].exists)
        XCTAssertEqual(canvas.value as? String, "Оригинал слева, 50 %")
        screenshot("comparison-01-opened", of: app)

        let middle = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
        let moved = canvas.value as? String ?? ""
        XCTAssertNotEqual(moved, "Оригинал слева, 50 %")
        screenshot("comparison-02-divider", of: app)

        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4)).doubleTap()
        sleep(1)
        XCTAssertEqual(canvas.value as? String, moved)
        screenshot("comparison-03-zoomed", of: app)
    }
}
