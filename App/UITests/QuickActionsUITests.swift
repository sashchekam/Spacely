import XCTest

/// On iOS 26 SpringBoard never settles while the menu is open (Liquid Glass), and XCTest waits 60 s before each
/// interaction. So the menu is opened only twice per test: the links of all items are checked by identifier (the action
/// type), and only two are tapped.
///
/// Items are found by identifier: SpringBoard shows the titles in the simulator language. Launched from the icon, the
/// app also follows the simulator language (English or Russian), not the Russian of the other UI tests.
final class QuickActionsUITests: XCTestCase {
    /// Same order as in `Project.swift`.
    private static let actions: [(titles: Set<String>, link: String)] = [
        (["Сжать видео", "Compress Videos"], "spacely://browser/videos"),
        (["Сжать скриншоты", "Compress Screenshots"], "spacely://browser/screenshots"),
        (["Сжать фото", "Compress Photos"], "spacely://browser/photos"),
        (["Выбрать вручную", "Choose Manually"], "spacely://pick"),
    ]

    @MainActor
    private var springboard: XCUIApplication {
        XCUIApplication(bundleIdentifier: "com.apple.springboard")
    }

    override func setUp() {
        continueAfterFailure = false
    }

    /// Launching from the icon passes no arguments, i.e. uses the real library: if access hasn't been granted yet, the
    /// test goes through onboarding.
    @MainActor
    func testQuickActions() {
        // The app isn't running but its scene session is restored: the action arrives when the scene connects.
        let app = XCUIApplication.spacely()
        app.launch()
        app.terminate()

        openQuickActions()
        for action in Self.actions {
            let item = springboard.buttons[action.link]
            XCTAssertTrue(item.exists, "Нет быстрого действия \(action.link)")
            XCTAssertTrue(
                action.titles.contains(item.label), "Название быстрого действия \(action.link): \(item.label)")
        }
        screenshot("quick-actions-menu", of: springboard)
        springboard.buttons[Self.actions[0].link].tap()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        // The list opens under the splash right away, while onboarding appears only after the overview has checked
        // access.
        let browser = app.navigationBars.matching(NSPredicate(format: "identifier IN {'Видео', 'Videos'}")).firstMatch
        let onboarding = app.buttons["onboarding.next"]
        let deadline = Date.now.addingTimeInterval(15)
        while app.launchSplash.exists || !(browser.exists || onboarding.exists), Date.now < deadline {
            RunLoop.current.run(until: .now.addingTimeInterval(0.25))
        }
        XCTAssertFalse(app.launchSplash.exists, "Сплэш не ушёл")
        if onboarding.exists {
            screenshot("quick-action-launch-onboarding", of: app)
            app.completeOnboarding()
            allowFullPhotoAccessIfAsked()
        }
        XCTAssertFalse(
            app.staticTexts["overview.noAccess"].exists,
            "Доступ к галерее запрещён раньше — сбросьте его: scripts/sim.sh privacy reset photos")
        XCTAssertTrue(browser.waitForExistence(timeout: 10), "Запуск с иконки не открыл «Видео»")
        screenshot("quick-action-launch", of: app)

        openQuickActions()
        springboard.buttons[Self.actions[3].link].tap()
        XCTAssertTrue(photosPicker(in: app).waitForExistence(timeout: 10), "Не открылся выбор фото")
        XCTAssertFalse(browser.exists)
        screenshot("quick-action-pick", of: app)
    }

    @MainActor
    private func openQuickActions(file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.press(.home)
        let icon = springboard.icons["Spacely"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), "Нет иконки на экране «Домой»", file: file, line: line)
        // A new app lands on the last Home Screen page.
        var swipes = 0
        while !icon.isHittable, swipes < 5 {
            springboard.swipeLeft()
            swipes += 1
        }
        icon.press(forDuration: 1.5)
        XCTAssertTrue(
            springboard.buttons[Self.actions[0].link].waitForExistence(timeout: 5),
            "Не открылось меню быстрых действий: \(springboard.buttons.allElementsBoundByIndex.map(\.label))",
            file: file, line: line)
    }

    /// `PhotosPicker` is drawn by another process, but its elements are visible in the app's tree. The tab next to
    /// Photos is "Albums" on iOS 17 and "Collections" on iOS 26.
    @MainActor
    private func photosPicker(in app: XCUIApplication) -> XCUIElement {
        let labels = ["Albums", "Collections", "Альбомы", "Коллекции"]
        return app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }
}
