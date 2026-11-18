import XCTest

/// Batch deletion on the real library: one `deleteAssets` call shows one system alert.
///
/// Launches the debug screen `DeletionCheckView` (`-SpacelyDeletionCheck YES`). Requires full library access
/// (`scripts/sim.sh allow-photos`); `scripts/sim.sh integration` runs this test last.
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

        app.buttons["debug.deletion.delete"].tap()
        respondToDeletionAlert(of: app, confirm: false)
        waitForLabel(of: status, beginningWith: "Отклонено")
        XCTAssertEqual(status.label, "Отклонено, на месте: \(total)")

        app.buttons["debug.deletion.delete"].tap()
        respondToDeletionAlert(of: app, confirm: true)
        waitForLabel(of: status, beginningWith: "Удалено")
        XCTAssertEqual(status.label, "Удалено: \(total)")
        XCTAssertFalse(deletionAlert(of: app).waitForExistence(timeout: 2), "Появился второй диалог удаления")
        screenshot("deletion-done", of: app)
    }
}
