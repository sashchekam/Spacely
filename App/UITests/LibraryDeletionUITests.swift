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
}
