import Foundation

/// Ссылки `spacely://…` для тех, кто открывает приложение извне и не знает `AppRoute` (он в `AppFeature`):
/// виджеты. Разбирает их `DeepLink` в `AppFeature`, соответствие маршрутам проверяет `AppRouteTests`.
/// Те же ссылки — у быстрых действий на иконке (`quickActions` в `Project.swift`).
public enum AppLink {
    public static let scheme = "spacely"

    /// Обзор (без доступа к галерее — онбординг или заглушка).
    public static let overview = URL(string: "\(scheme)://overview")!

    /// «Выбрать вручную»: обзор и `PhotosPicker`.
    public static let manualSelection = URL(string: "\(scheme)://pick")!

    /// Список категории.
    public static func category(_ category: MediaCategory) -> URL {
        URL(string: "\(scheme)://browser/\(category.rawValue)")!
    }
}
