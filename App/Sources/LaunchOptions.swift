import AppFeature
import Foundation

/// Аргументы запуска для разработки. Передаются так:
/// `xcrun simctl launch booted app.spacely.Spacely -SpacelyRoute browser/videos -SpacelyMock YES`
/// или галочками в схеме Spacely (Edit Scheme → Run → Arguments). Подробнее — `scripts/sim.sh help`.
struct LaunchOptions {
    /// `-SpacelyRoute <маршрут>` — экран при запуске, формат как у ссылок: `browser/videos`.
    var route: AppRoute?
    /// `-SpacelyMock YES` — фейковые данные вместо PhotoKit (`previewValue` всех зависимостей).
    var useMocks = false
    /// `-SpacelyLogActions YES` — печатать каждое действие и diff состояния в stdout.
    var logActions = false

    static var current: LaunchOptions {
        let defaults = UserDefaults.standard
        var options = LaunchOptions()
        if let string = defaults.string(forKey: "SpacelyRoute") {
            if case .route(let route) = DeepLink(string: string) {
                options.route = route
            } else {
                print("[Spacely] Неизвестный маршрут в -SpacelyRoute: \(string)")
            }
        }
        #if DEBUG
            options.useMocks = defaults.bool(forKey: "SpacelyMock")
            options.logActions = defaults.bool(forKey: "SpacelyLogActions")
        #endif
        return options
    }
}
