import XCTest

/// Сквозные проверки основного сценария на фейковых данных. Элементы ищутся по `accessibilityIdentifier`
/// (формат `<экран>.<элемент>`, например `browser.compress`).
final class NavigationUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// «Освободить место»: обзор → «Видео» → «Сжать» → шторка → прогресс → результат («Заменить»:
    /// оригиналы удаляются, появляется пояснение про «Недавно удалённые») → «Готово».
    @MainActor
    func testCompressionFlowFromOverview() {
        let app = XCUIApplication.spacely()
        app.launch()

        let freeable = app.staticTexts["overview.freeable"]
        XCTAssertTrue(freeable.waitForExistence(timeout: 5))
        waitForLabel(of: freeable, beginningWith: "Можно освободить ≈ 2")
        screenshot("01-overview", of: app)

        app.buttons["overview.category.videos"].tap()
        let compress = app.buttons["browser.compress"]
        XCTAssertTrue(app.waitUntilEnabled(compress))
        XCTAssertTrue(app.buttons["browser.selectAll"].exists)
        screenshot("02-browser", of: app)

        compress.tap()
        let start = app.buttons["compressionSetup.start"]
        XCTAssertTrue(app.waitUntilEnabled(start))
        app.buttons["compressionSetup.preset.maximum"].tap()
        screenshot("03-setup", of: app)

        start.tap()
        let status = app.staticTexts["compressionRun.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        // Фейковая очередь сжимает файл за ~1 с.
        waitForLabel(of: status, beginningWith: "Сжатие: готово", timeout: 5)
        sleep(3)
        screenshot("04-progress", of: app)

        // Фейковая очередь: каждый пятый файл — с ошибкой, остальные сжимаются, оригиналы удаляются без диалога.
        waitForLabel(of: status, beginningWith: "Сжато файлов", timeout: 30)
        XCTAssertTrue(app.staticTexts["compressionRun.deleted"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["compressionRun.retry"].exists)
        screenshot("05-result", of: app)

        app.buttons["compressionRun.done"].tap()
        XCTAssertTrue(app.buttons["browser.selectAll"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLaunchRouteOpensScreenDirectly() {
        let app = XCUIApplication.spacely(route: "settings")
        app.launch()
        XCTAssertTrue(app.navigationBars.staticTexts["Настройки"].waitForExistence(timeout: 5))
        screenshot("settings", of: app)
    }

    /// Первый запуск: доступ ещё не спрашивали — онбординг открывается сам, после ответа — обзор с суммой.
    @MainActor
    func testFirstLaunchShowsOnboarding() {
        let app = XCUIApplication.spacely(route: "overview", access: "notDetermined")
        app.launch()
        XCTAssertTrue(app.buttons["onboarding.next"].waitForExistence(timeout: 5))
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

    /// Ограниченный доступ — баннер; отказ — заглушка с «Открыть Настройки».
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

    /// Смена пресета в настройках сразу меняет «Можно освободить» на обзоре.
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
