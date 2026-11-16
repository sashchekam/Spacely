import XCTest

/// Пакетное удаление на настоящей галерее: один вызов `deleteAssets` — один системный диалог.
///
/// Приложение запускается на отладочном экране `DeletionCheckView` (`-SpacelyDeletionCheck YES`): он создаёт
/// несколько фото и добавляет к ним файлы, оставленные интеграционными тестами. Сначала тест отклоняет
/// удаление (файлы остаются), затем подтверждает — всё удаляется одним диалогом. Нужен полный доступ
/// к галерее (`scripts/sim.sh allow-photos`); `scripts/sim.sh integration` запускает тест последним.
final class LibraryDeletionUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testBatchDeletionNeedsOneConfirmation() {
        let app = XCUIApplication.spacely(mock: false)
        app.launchArguments += ["-SpacelyDeletionCheck", "YES"]
        app.launch()

        let status = app.staticTexts["debug.deletion.status"]
        waitForLabel(of: status, beginningWith: "Готово к удалению")
        let total = Int(status.label.split(separator: " ").last ?? "") ?? 0
        XCTAssertGreaterThanOrEqual(total, 3)

        // Отказ: ничего не удалено.
        app.buttons["debug.deletion.delete"].tap()
        respondToDeletionAlert(of: app, confirm: false)
        waitForLabel(of: status, beginningWith: "Отклонено")
        XCTAssertEqual(status.label, "Отклонено, на месте: \(total)")

        // Подтверждение: вся пачка удалена одним диалогом.
        app.buttons["debug.deletion.delete"].tap()
        respondToDeletionAlert(of: app, confirm: true)
        waitForLabel(of: status, beginningWith: "Удалено")
        XCTAssertEqual(status.label, "Удалено: \(total)")
        XCTAssertFalse(deletionAlert(of: app).waitForExistence(timeout: 2), "Появился второй диалог удаления")
        screenshot("deletion-done", of: app)
    }

    /// Диалог удаления показывает система; в зависимости от версии iOS он виден в приложении или в SpringBoard.
    @MainActor
    private func deletionAlert(of app: XCUIApplication) -> XCUIElement {
        let inApp = app.alerts.firstMatch
        if inApp.exists { return inApp }
        return XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
    }

    @MainActor
    private func respondToDeletionAlert(of app: XCUIApplication, confirm: Bool) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date.now.addingTimeInterval(15)
        var alert: XCUIElement?
        while alert == nil, Date.now < deadline {
            if app.alerts.firstMatch.exists {
                alert = app.alerts.firstMatch
            } else if springboard.alerts.firstMatch.exists {
                alert = springboard.alerts.firstMatch
            } else {
                RunLoop.current.run(until: .now.addingTimeInterval(0.25))
            }
        }
        guard let alert else {
            XCTFail("Нет системного диалога удаления")
            return
        }
        screenshot(confirm ? "deletion-alert-confirm" : "deletion-alert-decline", of: app)
        // Подписи зависят от версии iOS и языка симулятора.
        let predicate =
            confirm
            ? NSPredicate(format: "label ==[c] 'Delete' OR label ==[c] 'Удалить'")
            : NSPredicate(
                format:
                    "label CONTAINS[c] 'Allow' OR label CONTAINS[c] 'Cancel' OR label CONTAINS[c] 'разреш' OR label CONTAINS[c] 'Отмен'"
            )
        let button = alert.buttons.matching(predicate).firstMatch
        XCTAssertTrue(button.exists, "Нет кнопки в диалоге: \(alert.buttons.allElementsBoundByIndex.map(\.label))")
        button.tap()
    }

    @MainActor
    private func waitForLabel(of element: XCUIElement, beginningWith prefix: String, timeout: TimeInterval = 20) {
        let predicate = NSPredicate(format: "label BEGINSWITH %@", prefix)
        let result = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout)
        XCTAssertEqual(result, .completed, "Ожидалось «\(prefix)…», на экране: «\(element.label)»")
    }
}
