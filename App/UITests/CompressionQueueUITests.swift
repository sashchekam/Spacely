import XCTest

/// Очередь на настоящей галерее: пачка переживает выгрузку приложения из памяти.
///
/// Сценарий: «Видео» → «Сжать» (режим «Заменить») → приложение завершается посреди пачки → при запуске на обзоре
/// баннер «Сжатие прервано: готово N из M» → «Продолжить» → пачка доходит до конца → один системный диалог
/// удаления оригиналов → «Удалить».
///
/// Нужны полный доступ к галерее (`scripts/sim.sh allow-photos`) и несколько видео в ней — например,
/// `scripts/sim.sh media Fixtures/simulator/screencast-*.mov`. HEVC в симуляторе кодируется медленнее реального
/// времени, поэтому приложение успевает завершиться посреди пачки. Без видео тест пропускается.
final class CompressionQueueUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testInterruptedBatchResumesAfterRelaunch() throws {
        let app = XCUIApplication.spacely(route: "compress/videos", mock: false)
        app.launch()

        let start = app.buttons["compressionSetup.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        let enabled = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)],
            timeout: 30)
        if enabled != .completed {
            throw XCTSkip("В галерее нет видео для сжатия: scripts/sim.sh media Fixtures/simulator/screencast-*.mov")
        }
        screenshot("queue-01-setup", of: app)
        start.tap()

        let status = app.staticTexts["compressionRun.status"]
        waitForLabel(of: status, beginningWith: "Сжатие: готово", timeout: 10)
        screenshot("queue-02-running", of: app)

        // Выгрузка из памяти посреди пачки.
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

        // «Заменить»: один системный диалог на всю пачку, если что-то сжалось.
        if !resumedStatus.label.hasPrefix("Сжато файлов: 0 ") {
            respondToDeletionAlert(of: relaunched, confirm: true, screenshotName: "queue-04-delete-alert")
            XCTAssertTrue(relaunched.staticTexts["compressionRun.deleted"].waitForExistence(timeout: 15))
        }
        screenshot("queue-05-done", of: relaunched)

        relaunched.buttons["compressionRun.done"].tap()
        XCTAssertFalse(relaunched.buttons["overview.compression"].waitForExistence(timeout: 3))
    }
}
