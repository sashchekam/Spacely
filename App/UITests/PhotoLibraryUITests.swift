import XCTest

/// Сквозная проверка сканера на настоящей галерее симулятора (без моков).
///
/// `simctl privacy grant photos` на PhotoKit не действует — статус остаётся «не определён», поэтому
/// доступ выдаётся так же, как у пользователя: онбординг → системный диалог → «Полный доступ».
/// После теста доступ у приложения остаётся — `scripts/sim.sh run` без `--mock` покажет настоящую галерею.
final class PhotoLibraryUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testFullAccessScansLibrary() {
        let app = XCUIApplication.spacely(route: "onboarding", mock: false)
        app.launch()

        app.completeOnboarding()
        allowFullPhotoAccessIfAsked()

        // Пока сканер читает галерею, на месте суммы — «Анализируем галерею» (`overview.analysis`); сумма
        // появляется, когда он закончил.
        let freeable = app.staticTexts["overview.freeable"]
        let counted = NSPredicate(format: "exists == true AND NOT (label CONTAINS '—')")
        let result = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: counted, object: freeable)], timeout: 60)
        screenshot("overview-live", of: app)
        if result != .completed {
            XCTAssertFalse(
                app.staticTexts["overview.noAccess"].exists,
                "Доступ к галерее запрещён раньше — сбросьте его: scripts/sim.sh privacy reset photos")
            XCTFail("Сканер не посчитал сумму за 60 с: \(freeable.exists ? freeable.label : "суммы нет")")
        }
    }

    /// Нажимает «Полный доступ» в системном диалоге; если доступ уже выдан, диалога нет.
    @MainActor
    private func allowFullPhotoAccessIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 5) else { return }
        // Подпись зависит от версии iOS и языка симулятора.
        let fullAccess = alert.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'Full' OR label CONTAINS[c] 'полный' OR label CONTAINS[c] 'всем'")
        ).firstMatch
        XCTAssertTrue(
            fullAccess.exists, "Нет кнопки полного доступа: \(alert.buttons.allElementsBoundByIndex.map(\.label))")
        fullAccess.tap()
    }
}
