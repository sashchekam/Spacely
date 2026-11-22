import XCTest

/// The queue on the real library: the batch survives the app being terminated midway.
///
/// `scripts/sim.sh queue-uitest` creates the simulator, imports videos and grants access.
final class CompressionQueueUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testInterruptedBatchResumesAfterRelaunch() throws {
        let requiresFixtures = ProcessInfo.processInfo.environment["SPACELY_REQUIRE_QUEUE_FIXTURES"] == "YES"
        let app = XCUIApplication.spacely(route: "compress/videos", mock: false)
        app.launch()

        let start = app.buttons["compressionSetup.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        let enabled = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)],
            timeout: 30)
        if enabled != .completed {
            XCTAssertFalse(requiresFixtures, "Сгенерированные видео недоступны для сжатия")
            throw XCTSkip("В галерее нет видео для сжатия. Запустите scripts/sim.sh queue-uitest")
        }
        screenshot("queue-01-setup", of: app)
        start.tap()

        let status = app.staticTexts["compressionRun.status"]
        waitForLabel(of: status, beginningWith: "Сжатие: готово", timeout: 10)
        screenshot("queue-02-running", of: app)

        app.terminate()
        let relaunched = XCUIApplication.spacely(route: "overview", mock: false)
        relaunched.launch()

        let banner = relaunched.buttons["overview.compression"]
        waitForLabel(of: banner, beginningWith: "Сжатие прервано", timeout: 15)
        screenshot("queue-03-interrupted", of: relaunched)
        relaunched.buttons["overview.compression.resume"].tap()

        let resumedStatus = relaunched.staticTexts["compressionRun.status"]
        XCTAssertTrue(resumedStatus.waitForExistence(timeout: 10))
        waitForLabel(of: resumedStatus, beginningWith: "Сжато файлов", timeout: 600)
        if requiresFixtures {
            XCTAssertTrue(resumedStatus.label.hasPrefix("Сжато файлов: 3 из 3"), resumedStatus.label)
        }

        // Replace mode: one system alert for the whole batch, if anything was compressed.
        if !resumedStatus.label.hasPrefix("Сжато файлов: 0 ") {
            respondToDeletionAlert(of: relaunched, confirm: true, screenshotName: "queue-04-delete-alert")
            XCTAssertTrue(relaunched.staticTexts["compressionRun.deleted"].waitForExistence(timeout: 15))
        }
        screenshot("queue-05-done", of: relaunched)

        relaunched.buttons["compressionRun.done"].tap()
        XCTAssertFalse(relaunched.buttons["overview.compression"].waitForExistence(timeout: 3))
    }
}
