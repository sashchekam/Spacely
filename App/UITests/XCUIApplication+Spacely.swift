import XCTest

extension XCUIApplication {
    /// Same launch arguments as `scripts/sim.sh run`. Tests look for Russian labels, so the app runs in Russian
    /// whatever the simulator language is; `language: nil` keeps the language the system and the app settings pick.
    @MainActor
    static func spacely(
        route: String? = nil, mock: Bool = true, access: String? = nil, language: String? = "ru",
        remoteConfig: String? = nil, scenario: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-SpacelyMock", mock ? "YES" : "NO"]
        if let language {
            app.launchArguments += ["-AppleLanguages", "(\(language))"]
        }
        if let route {
            app.launchArguments += ["-SpacelyRoute", route]
        }
        if let access {
            app.launchArguments += ["-SpacelyAccess", access]
        }
        if let scenario {
            app.launchArguments += ["-SpacelyScenario", scenario]
        }
        // A JSON object of parameter overrides: `{"demo_limit": 3}`.
        if let remoteConfig {
            app.launchArguments += ["-SpacelyRemoteConfig", remoteConfig]
        }
        return app
    }

    @MainActor
    var launchSplash: XCUIElement {
        descendants(matching: .any)["launch.splash"]
    }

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

    @MainActor
    func waitUntilEnabled(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate(format: "exists == true AND isEnabled == true")
        return XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }
}

extension XCTestCase {
    /// `scripts/sim.sh uitest` exports attachments to `.build/screenshots/uitest/`.
    @MainActor
    func screenshot(_ name: String, of app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

// MARK: - System alerts and label waits

extension XCTestCase {
    /// No alert if access has already been granted.
    @MainActor
    func allowFullPhotoAccessIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 5) else { return }
        // The label depends on the iOS version and the simulator language.
        let fullAccess = alert.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'Full' OR label CONTAINS[c] 'полный' OR label CONTAINS[c] 'всем'")
        ).firstMatch
        XCTAssertTrue(
            fullAccess.exists, "Нет кнопки полного доступа: \(alert.buttons.allElementsBoundByIndex.map(\.label))")
        fullAccess.tap()
    }
}

extension XCTestCase {
    /// Depending on the iOS version, the alert is visible in the app or in SpringBoard.
    @MainActor
    func deletionAlert(of app: XCUIApplication) -> XCUIElement {
        let inApp = app.alerts.firstMatch
        if inApp.exists { return inApp }
        return XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
    }

    @MainActor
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
        // Labels depend on the iOS version and the simulator language.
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
        let predicate = NSPredicate(format: "exists == true AND label BEGINSWITH %@", prefix)
        let result = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout)
        XCTAssertEqual(
            result, .completed,
            "Ожидалось «\(prefix)…», на экране: \(element.exists ? "«\(element.label)»" : "элемент отсутствует")")
    }
}
