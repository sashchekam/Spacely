import XCTest

/// The "Can free up" Home Screen widget.
///
/// SpringBoard labels, the widget and the app opened from it follow the simulator language (English or Russian), not the
/// Russian of the other UI tests. The test presses Home, so don't run other UI tests on the same simulator in parallel.
final class WidgetsUITests: XCTestCase {
    @MainActor
    private var springboard: XCUIApplication {
        XCUIApplication(bundleIdentifier: "com.apple.springboard")
    }

    /// The app icon has no `value`, the widget does.
    @MainActor
    private var spacelyWidget: XCUIElement {
        springboard.icons.matching(
            NSPredicate(format: "identifier == 'Spacely' AND (value BEGINSWITH 'Widget' OR value BEGINSWITH 'Виджет')")
        ).firstMatch
    }

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testMediumWidgetOpensCategoryAndOverview() {
        // Mocks write their totals snapshot to the App Group (`WidgetSnapshotClient.live`).
        let app = XCUIApplication.spacely()
        app.launch()
        let freeable = app.descendants(matching: .any)["overview.freeable"]
        XCTAssertTrue(freeable.waitForExistence(timeout: 15), "Обзор не посчитал суммы")

        XCUIDevice.shared.press(.home)
        let widget = addMediumWidget()
        let videos = widget.buttons.matching(
            NSPredicate(format: "label BEGINSWITH 'Видео' OR label BEGINSWITH 'Videos'")
        ).firstMatch
        XCTAssertTrue(videos.waitForExistence(timeout: 10), "Виджет не отрисовался:\n\(widget.debugDescription)")
        XCTAssertTrue(videos.label.contains("≈"), "У «Видео» нет суммы: \(videos.label)")
        screenshot("widget-medium", of: springboard)

        videos.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        let browser = app.navigationBars.matching(NSPredicate(format: "identifier IN {'Видео', 'Videos'}")).firstMatch
        XCTAssertTrue(browser.waitForExistence(timeout: 10), "Строка «Видео» не открыла список")
        screenshot("widget-opened-videos", of: app)

        XCUIDevice.shared.press(.home)
        let summary = widget.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH 'Можно освободить' OR label BEGINSWITH 'Can Be Freed Up'")
        ).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        summary.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(browser.waitForNonExistence(timeout: 10), "Касание по сумме не открыло обзор")
        XCTAssertTrue(freeable.exists)

        XCUIDevice.shared.press(.home)
        removeWidget(widget)
    }

    // MARK: - SpringBoard

    /// Reuses a widget left over from a failed run.
    @MainActor
    private func addMediumWidget(file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let widget = spacelyWidget
        if widget.exists {
            return widget
        }
        enterEditMode(file: file, line: line)
        // iOS 26: Edit → Add Widget; on iOS 17 the "+" button is visible right away.
        let edit = button(labels: ["Edit", "Изменить"])
        if edit.exists {
            edit.tap()
        }
        // The gallery button label starts with a thin space before the "+" glyph.
        let addWidget = springboard.buttons.matching(
            NSPredicate(format: "label ENDSWITH 'Add Widget' OR label ENDSWITH 'Добавить виджет'")
        ).firstMatch
        XCTAssertTrue(addWidget.waitForExistence(timeout: 5), "Нет «Добавить виджет»", file: file, line: line)
        addWidget.tap()

        let search = springboard.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "Не открылась галерея виджетов", file: file, line: line)
        search.tap()
        search.typeText("Spacely")
        let result = springboard.cells.matching(NSPredicate(format: "label == 'Spacely'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10), "Spacely нет в галерее виджетов", file: file, line: line)
        result.tap()

        // The gallery starts with the small size; the medium one is the next page.
        let title = "(label CONTAINS 'Можно освободить' OR label CONTAINS 'Can Be Freed Up')"
        let preview = springboard.buttons.matching(NSPredicate(format: title)).firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5), file: file, line: line)
        preview.swipeLeft()
        let medium = springboard.buttons.matching(
            NSPredicate(format: "\(title) AND (value CONTAINS 'Medium' OR value CONTAINS 'Средний')")
        ).firstMatch
        XCTAssertTrue(medium.waitForExistence(timeout: 5), "Нет среднего размера", file: file, line: line)
        addWidget.tap()

        button(labels: ["Done", "Готово"]).tap()
        XCTAssertTrue(
            widget.waitForExistence(timeout: 5), "Виджет не появился на экране «Домой»", file: file, line: line)
        return widget
    }

    @MainActor
    private func removeWidget(_ widget: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        enterEditMode(file: file, line: line)
        widget.buttons["DeleteButton"].tap()
        let remove = springboard.alerts.buttons.matching(NSPredicate(format: "label IN {'Remove', 'Удалить'}"))
            .firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "Нет подтверждения удаления", file: file, line: line)
        remove.tap()
        button(labels: ["Done", "Готово"]).tap()
        XCTAssertTrue(widget.waitForNonExistence(timeout: 5), "Виджет не удалился", file: file, line: line)
    }

    /// Searches for empty space in the dock first (two apps on the simulator), then below the icons.
    @MainActor
    private func enterEditMode(file: StaticString = #filePath, line: UInt = #line) {
        let done = button(labels: ["Done", "Готово"])
        for point in [CGVector(dx: 0.9, dy: 0.93), CGVector(dx: 0.5, dy: 0.62)] {
            springboard.coordinate(withNormalizedOffset: point).press(forDuration: 2)
            if done.waitForExistence(timeout: 3) {
                return
            }
        }
        XCTFail("Экран «Домой» не перешёл в режим редактирования", file: file, line: line)
    }

    @MainActor
    private func button(labels: [String]) -> XCUIElement {
        springboard.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }
}
