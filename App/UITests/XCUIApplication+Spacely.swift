import XCTest

extension XCUIApplication {
    /// Приложение с теми же аргументами запуска, что и у `scripts/sim.sh run`.
    ///
    /// - Parameters:
    ///   - route: экран при запуске, например `"browser/videos"` (см. `AppRoute`).
    ///   - mock: фейковые данные вместо галереи.
    @MainActor
    static func spacely(route: String? = nil, mock: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-SpacelyMock", mock ? "YES" : "NO"]
        if let route {
            app.launchArguments += ["-SpacelyRoute", route]
        }
        return app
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
