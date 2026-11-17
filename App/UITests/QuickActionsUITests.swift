import XCTest

/// Быстрые действия на иконке (долгое нажатие на экране «Домой», `UIApplicationShortcutItems` в `Project.swift`).
///
/// На iOS 26 SpringBoard с открытым меню не затихает (Liquid Glass), и XCTest перед каждым действием в нём ждёт
/// по 60 с. Поэтому меню открывается за тест дважды: ссылки всех пунктов проверяются по идентификатору (у пункта меню
/// это тип действия), а нажимаются два — запуск с иконки и действие в работающем приложении. На iOS 17 тест идёт ≈ 30 с.
final class QuickActionsUITests: XCTestCase {
    /// Пункты меню и их ссылки (`AppRoute`) — в том же порядке, что в `Project.swift`.
    private static let actions: [(title: String, link: String)] = [
        ("Сжать видео", "spacely://browser/videos"),
        ("Сжать скриншоты", "spacely://browser/screenshots"),
        ("Сжать фото", "spacely://browser/photos"),
        ("Выбрать вручную", "spacely://pick"),
    ]

    @MainActor
    private var springboard: XCUIApplication {
        XCUIApplication(bundleIdentifier: "com.apple.springboard")
    }

    override func setUp() {
        continueAfterFailure = false
    }

    /// Запуск с иконки идёт без аргументов, то есть на настоящей галерее симулятора: если доступ ещё не выдан,
    /// онбординг остаётся поверх «Видео» — тест проходит его и выдаёт доступ.
    @MainActor
    func testQuickActions() {
        // Приложение не запущено, но сессия его сцены сохранилась: действие приходит при подключении сцены
        // (`configurationForConnecting` у восстановленной сессии не вызывается).
        let app = XCUIApplication.spacely()
        app.launch()
        app.terminate()

        openQuickActions()
        for action in Self.actions {
            let item = springboard.buttons[action.title]
            XCTAssertTrue(item.exists, "Нет быстрого действия «\(action.title)»")
            XCTAssertEqual(item.identifier, action.link, "Ссылка быстрого действия «\(action.title)»")
        }
        screenshot("quick-actions-menu", of: springboard)
        springboard.buttons["Сжать видео"].tap()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        // Список открыт под сплэшем сразу, а онбординг появляется, когда обзор проверил доступ, — тогда же уходит
        // сплэш. Решать, есть ли онбординг, можно только после этого.
        let browser = app.navigationBars["Видео"]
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

        // Работающее приложение: «Выбрать вручную» закрывает список и открывает `PhotosPicker` поверх обзора.
        openQuickActions()
        springboard.buttons["Выбрать вручную"].tap()
        XCTAssertTrue(photosPicker(in: app).waitForExistence(timeout: 10), "Не открылся выбор фото")
        XCTAssertFalse(browser.exists)
        screenshot("quick-action-pick", of: app)
    }

    /// «Домой» и долгое нажатие на иконку Spacely — меню быстрых действий.
    @MainActor
    private func openQuickActions(file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.press(.home)
        let icon = springboard.icons["Spacely"]
        XCTAssertTrue(icon.waitForExistence(timeout: 10), "Нет иконки на экране «Домой»", file: file, line: line)
        // Новое приложение попадает на последнюю страницу экрана «Домой».
        var swipes = 0
        while !icon.isHittable, swipes < 5 {
            springboard.swipeLeft()
            swipes += 1
        }
        icon.press(forDuration: 1.5)
        XCTAssertTrue(
            springboard.buttons[Self.actions[0].title].waitForExistence(timeout: 5),
            "Не открылось меню быстрых действий: \(springboard.buttons.allElementsBoundByIndex.map(\.label))",
            file: file, line: line)
    }

    /// `PhotosPicker` рисует другой процесс, но его элементы видны в дереве приложения. Вкладка рядом с «Фото» —
    /// «Альбомы» на iOS 17 и «Коллекции» на iOS 26 (подпись — на языке симулятора); на обзоре таких подписей нет.
    @MainActor
    private func photosPicker(in app: XCUIApplication) -> XCUIElement {
        let labels = ["Albums", "Collections", "Альбомы", "Коллекции"]
        return app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }
}
