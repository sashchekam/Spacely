import XCTest

/// Choosing the language in Settings: the app closes, and the next launch is in the chosen language.
///
/// Runs without `-AppleLanguages`, which would override the choice: before and after, the app follows the simulator
/// language (English or Russian). Ends by choosing the system language again.
final class LanguageUITests: XCTestCase {
    private static let closeLabels = ["Close Spacely", "Закрыть Spacely", "Spacely schließen"]

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testChosenLanguageAppliesAfterReopening() {
        let app = XCUIApplication.spacely(route: "settings", language: nil)
        app.launch()
        if settingsTitle(in: app, among: ["Settings", "Настройки", "Einstellungen"]) == "Einstellungen" {
            // Left over from a failed run.
            chooseSystemLanguage(in: app)
            app.launch()
        }
        let systemTitle = settingsTitle(in: app, among: ["Settings", "Настройки"])

        choose(in: app) { $0.buttons["Deutsch"] }
        screenshot("language-alert", of: app)
        closeFromAlert(app)

        app.launch()
        XCTAssertTrue(
            app.navigationBars.staticTexts["Einstellungen"].waitForExistence(timeout: 10), "Не открылось на немецком")
        let language = app.buttons["settings.language"]
        scrollTo(language, in: app)
        XCTAssertFalse(app.buttons["settings.language.quit"].exists, "Перезапуск не нужен, а кнопка есть")
        screenshot("language-german", of: app)

        chooseSystemLanguage(in: app)
        app.launch()
        XCTAssertTrue(
            app.navigationBars.staticTexts[systemTitle].waitForExistence(timeout: 10), "Не вернулся язык системы")
    }

    /// In German: "System (English)" or "System (Русский)".
    @MainActor
    private func chooseSystemLanguage(in app: XCUIApplication) {
        choose(in: app) { $0.buttons.matching(NSPredicate(format: "label BEGINSWITH 'System ('")).firstMatch }
        closeFromAlert(app)
    }

    @MainActor
    private func settingsTitle(in app: XCUIApplication, among titles: [String]) -> String {
        let title = app.navigationBars.staticTexts.matching(NSPredicate(format: "label IN %@", titles)).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Нет настроек")
        return title.label
    }

    @MainActor
    private func choose(in app: XCUIApplication, item: (XCUIApplication) -> XCUIElement) {
        let language = app.buttons["settings.language"]
        scrollTo(language, in: app)
        language.tap()
        let option = item(app)
        XCTAssertTrue(option.waitForExistence(timeout: 5), "Нет языка в меню")
        option.tap()
    }

    @MainActor
    private func closeFromAlert(_ app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Нет предложения перезапустить")
        alert.buttons.matching(NSPredicate(format: "label IN %@", Self.closeLabels)).firstMatch.tap()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "Приложение не закрылось")
    }

    /// `Form` is lazy: a row below the screen isn't in the tree until scrolled to.
    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        var swipes = 0
        while !(element.exists && element.isHittable), swipes < 6 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(element.isHittable, "Нет выбора языка")
    }
}
