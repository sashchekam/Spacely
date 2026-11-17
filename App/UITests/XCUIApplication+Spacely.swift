import XCTest

extension XCUIApplication {
    /// Приложение с теми же аргументами запуска, что и у `scripts/sim.sh run`.
    ///
    /// - Parameters:
    ///   - route: экран при запуске, например `"browser/videos"` (см. `AppRoute`).
    ///   - mock: фейковые данные вместо галереи.
    ///   - access: доступ к галерее в режиме моков (`notDetermined`, `limited`, `denied`); по умолчанию полный.
    @MainActor
    static func spacely(route: String? = nil, mock: Bool = true, access: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-SpacelyMock", mock ? "YES" : "NO"]
        if let route {
            app.launchArguments += ["-SpacelyRoute", route]
        }
        if let access {
            app.launchArguments += ["-SpacelyAccess", access]
        }
        return app
    }

    /// Сплэш при запуске (`LaunchSplash`): есть, пока не закончится переход к первому экрану.
    @MainActor
    var launchSplash: XCUIElement {
        descendants(matching: .any)["launch.splash"]
    }

    /// Пролистать онбординг до последней страницы и нажать «Разрешить доступ к фото».
    @MainActor
    func completeOnboarding(file: StaticString = #filePath, line: UInt = #line) {
        let next = buttons["onboarding.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "Нет онбординга", file: file, line: line)
        while next.exists {
            next.tap()
        }
        let allow = buttons["onboarding.continue"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5), file: file, line: line)
        allow.tap()
    }

    /// Дождаться, пока кнопка станет доступной (например, «Сжать» — после загрузки файлов).
    @MainActor
    func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate(format: "exists == true AND isEnabled == true")
        return XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }
}

extension XCTestCase {
    /// Скриншот во вложения теста. `scripts/sim.sh uitest` выгружает их в `.build/screenshots/uitest/`.
    @MainActor
    func screenshot(_ name: String, of app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

// MARK: - Системные диалоги и ожидание подписи

extension XCTestCase {
    /// Нажимает «Полный доступ» в системном запросе доступа к фото; если доступ уже выдан, запроса нет.
    @MainActor
    func allowFullPhotoAccessIfAsked() {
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

extension XCTestCase {
    /// Диалог удаления показывает система; в зависимости от версии iOS он виден в приложении или в SpringBoard.
    @MainActor
    func deletionAlert(of app: XCUIApplication) -> XCUIElement {
        let inApp = app.alerts.firstMatch
        if inApp.exists { return inApp }
        return XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
    }

    @MainActor
    /// Ответить на системный диалог удаления: `confirm` — «Удалить», иначе — отказ.
    ///
    /// - Parameter screenshotName: имя скриншота диалога; по умолчанию `deletion-alert-confirm` / `-decline`.
    func respondToDeletionAlert(of app: XCUIApplication, confirm: Bool, screenshotName: String? = nil) {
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
        screenshot(screenshotName ?? (confirm ? "deletion-alert-confirm" : "deletion-alert-decline"), of: app)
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
    func waitForLabel(of element: XCUIElement, beginningWith prefix: String, timeout: TimeInterval = 20) {
        let predicate = NSPredicate(format: "label BEGINSWITH %@", prefix)
        let result = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout)
        XCTAssertEqual(result, .completed, "Ожидалось «\(prefix)…», на экране: «\(element.label)»")
    }
}
