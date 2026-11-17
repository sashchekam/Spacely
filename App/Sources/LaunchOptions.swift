import AppFeature
import Foundation
import SpacelyCore

/// Аргументы запуска для разработки. Передаются так:
/// `xcrun simctl launch booted app.spacely.Spacely -SpacelyRoute browser/videos -SpacelyMock YES`
/// или галочками в схеме Spacely (Edit Scheme → Run → Arguments). Подробнее — `scripts/sim.sh help`.
struct LaunchOptions {
    /// `-SpacelyRoute <маршрут>` — экран при запуске, формат как у ссылок: `browser/videos`.
    var route: AppRoute?
    /// `-SpacelyMock YES` — фейковые данные вместо PhotoKit (`previewValue` всех зависимостей).
    var useMocks = false
    /// `-SpacelyAccess limited` — доступ к галерее в режиме моков: `notDetermined` (онбординг), `limited`
    /// (баннер), `denied` (заглушка). Без аргумента — полный доступ.
    var mockAccess: LibraryAccess?
    /// `-SpacelyLogActions YES` — печатать каждое действие и diff состояния в stdout.
    var logActions = false
    /// `-SpacelyDeletionCheck YES` — вместо приложения экран проверки пакетного удаления
    /// (`DeletionCheckView`, UI-тест `LibraryDeletionUITests`). Только Debug.
    var deletionCheck = false
    /// Процесс — хост интеграционных тестов (`SpacelyIntegrationTests`): интерфейс и зависимости
    /// не поднимаются, чтобы сканер не работал параллельно с тестами.
    var isTestHost = false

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
            options.mockAccess = defaults.string(forKey: "SpacelyAccess").flatMap(LibraryAccess.init(rawValue:))
            options.logActions = defaults.bool(forKey: "SpacelyLogActions")
            options.deletionCheck = defaults.bool(forKey: "SpacelyDeletionCheck")
            options.isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #endif
        return options
    }
}
