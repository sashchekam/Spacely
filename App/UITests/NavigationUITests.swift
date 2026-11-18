import XCTest

final class NavigationUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testCompressionFlowFromOverview() {
        let app = XCUIApplication.spacely()
        app.launch()

        let freeable = app.staticTexts["overview.freeable"]
        XCTAssertTrue(freeable.waitForExistence(timeout: 5))
        waitForLabel(of: freeable, beginningWith: "Можно освободить ≈ 2")
        screenshot("01-overview", of: app)

        app.buttons["overview.category.videos"].tap()
        let selectAll = app.buttons["browser.selectAll"]
        XCTAssertTrue(app.waitUntilEnabled(selectAll))
        let compress = app.buttons["browser.compress"]
        XCTAssertTrue(compress.exists)
        XCTAssertFalse(compress.isEnabled)
        selectAll.tap()
        XCTAssertTrue(app.waitUntilEnabled(compress))
        screenshot("02-browser", of: app)

        compress.tap()
        let start = app.buttons["compressionSetup.start"]
        XCTAssertTrue(app.waitUntilEnabled(start))
        app.buttons["compressionSetup.preset.maximum"].tap()
        screenshot("03-setup", of: app)

        start.tap()
        let status = app.staticTexts["compressionRun.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        // The fake queue compresses a file in about a second.
        waitForLabel(of: status, beginningWith: "Сжатие: готово", timeout: 5)
        sleep(3)
        screenshot("04-progress", of: app)

        // The fake queue fails every fifth file and deletes originals without an alert.
        waitForLabel(of: status, beginningWith: "Сжато файлов", timeout: 30)
        XCTAssertTrue(app.staticTexts["compressionRun.deleted"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["compressionRun.retry"].exists)
        screenshot("05-result", of: app)

        app.buttons["compressionRun.done"].tap()
        XCTAssertTrue(app.buttons["browser.selectAll"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSelectionIsLimitedToTenFiles() {
        let app = XCUIApplication.spacely(route: "browser/videos")
        app.launch()

        let summary = app.descendants(matching: .any)["browser.selectionSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        waitForLabel(of: summary, beginningWith: "Ничего не выбрано")
        let first = app.buttons["browser.item.preview-video-1"]
        first.tap()
        waitForLabel(of: summary, beginningWith: "Выбрано 1 из 10")

        app.buttons["browser.selectAll"].tap()
        waitForLabel(of: summary, beginningWith: "Выбрано 10 из 10")
        XCTAssertEqual(app.buttons["browser.selectAll"].label, "Снять выбор")

        app.buttons["browser.item.preview-video-cinematic"].tap()
        let hint = NSPredicate(format: "label CONTAINS %@", "больше 10 файлов за раз")
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: hint, object: summary)], timeout: 5),
            .completed, "Нет подсказки о лимите: \(summary.label)")
        XCTAssertFalse(app.buttons["browser.item.preview-video-cinematic"].isSelected)
        screenshot("browser-limit", of: app)

        first.tap()
        app.buttons["browser.item.preview-video-cinematic"].tap()
        waitForLabel(of: summary, beginningWith: "Выбрано 10 из 10")
        XCTAssertTrue(app.buttons["browser.item.preview-video-cinematic"].isSelected)
    }

    @MainActor
    func testLaunchRouteOpensScreenDirectly() {
        let app = XCUIApplication.spacely(route: "settings")
        app.launch()
        XCTAssertTrue(app.navigationBars.staticTexts["Настройки"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.launchSplash.exists, "С маршрутом сплэша нет")
        screenshot("settings", of: app)
    }

    @MainActor
    func testLaunchSplashGivesWayToOverview() {
        let app = XCUIApplication.spacely()
        app.launch()
        let freeable = app.staticTexts["overview.freeable"]
        XCTAssertTrue(freeable.waitForExistence(timeout: 5))
        XCTAssertTrue(app.launchSplash.waitForNonExistence(timeout: 5), "Сплэш не ушёл")
        XCTAssertTrue(app.buttons["overview.category.videos"].isHittable)
        screenshot("launch-overview", of: app)
    }

    @MainActor
    func testFirstLaunchShowsOnboarding() {
        let app = XCUIApplication.spacely(access: "notDetermined")
        app.launch()
        XCTAssertTrue(app.buttons["onboarding.next"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.launchSplash.waitForNonExistence(timeout: 5), "Сплэш не ушёл")
        screenshot("onboarding-1", of: app)
        app.buttons["onboarding.next"].tap()
        screenshot("onboarding-2", of: app)
        app.buttons["onboarding.next"].tap()
        XCTAssertTrue(app.buttons["onboarding.continue"].waitForExistence(timeout: 5))
        screenshot("onboarding-3", of: app)
        app.buttons["onboarding.continue"].tap()
        let freeable = app.staticTexts["overview.freeable"]
        XCTAssertTrue(freeable.waitForExistence(timeout: 5))
        waitForLabel(of: freeable, beginningWith: "Можно освободить ≈ 2")
    }

    @MainActor
    func testAccessStates() {
        let limited = XCUIApplication.spacely(access: "limited")
        limited.launch()
        XCTAssertTrue(limited.buttons["overview.limited.select"].waitForExistence(timeout: 5))
        screenshot("overview-limited", of: limited)
        limited.terminate()

        let denied = XCUIApplication.spacely(access: "denied")
        denied.launch()
        XCTAssertTrue(denied.staticTexts["overview.noAccess"].waitForExistence(timeout: 5))
        XCTAssertTrue(denied.buttons["overview.openSettings"].exists)
        screenshot("overview-denied", of: denied)
    }

    @MainActor
    func testSettingsChangeFreeableAmount() {
        let app = XCUIApplication.spacely()
        app.launch()
        let freeable = app.staticTexts["overview.freeable"]
        waitForLabel(of: freeable, beginningWith: "Можно освободить ≈ 2")
        let before = freeable.label

        app.buttons["overview.settings"].tap()
        app.buttons["settings.preset"].tap()
        app.buttons["Высокое качество"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let changed = NSPredicate(format: "label != %@", before)
        XCTAssertEqual(
            XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: changed, object: freeable)], timeout: 5),
            .completed, "Сумма не изменилась: \(freeable.label)")
        screenshot("overview-high-quality", of: app)
    }
}
