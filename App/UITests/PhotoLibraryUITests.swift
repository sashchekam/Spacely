import XCTest

/// End-to-end scanner check on the simulator's real library.
///
/// `simctl privacy grant photos` has no effect on PhotoKit, so access is granted the way a user does it: onboarding →
/// system alert → "Full Access". Access stays granted after the test.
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

        // While the scanner reads the library, the total is replaced by `overview.analysis`.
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
}
