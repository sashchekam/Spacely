import Foundation
import SpacelyCore

/// Экран, который можно открыть по ссылке `spacely://…` или аргументом запуска `-SpacelyRoute …`.
///
/// Каждый маршрут полностью задаёт навигационное состояние, поэтому результат не зависит от того,
/// что было открыто до этого. Это главный способ быстро попасть на нужный экран при разработке:
///
/// | Ссылка | Экран |
/// | --- | --- |
/// | `spacely://overview` | Обзор |
/// | `spacely://pick` | Обзор и выбор файлов вручную (`PhotosPicker`) |
/// | `spacely://onboarding` | Онбординг |
/// | `spacely://browser/videos` | Список категории (`videos`, `large-videos`, `raw`, `screenshots`, `photos`) |
/// | `spacely://compare/videos?item=<localIdentifier>` | Сравнение до/после поверх списка категории |
/// | `spacely://settings` | Настройки |
/// | `spacely://compress` | Шторка сжатия для ручного выбора |
/// | `spacely://compress/videos` | Шторка сжатия поверх списка категории |
/// | `spacely://progress` | Прогресс и результат сжатия |
///
/// Быстрые действия на иконке приложения (`UIApplicationShortcutItems` в `Project.swift`) — тоже ссылки.
public enum AppRoute: Equatable, Sendable {
    case overview
    /// «Выбрать вручную» на обзоре: `PhotosPicker`, если есть доступ к галерее.
    case manualSelection
    case onboarding
    case browser(MediaCategory)
    case comparison(MediaCategory, itemID: String)
    case settings
    case compressionSetup(MediaCategory?)
    case compressionRun

    /// Разбирает компоненты пути: `["browser", "videos"]` + query.
    init?(components: [String], query: [String: String]) {
        guard let head = components.first else {
            self = .overview
            return
        }
        let tail = Array(components.dropFirst())
        switch (head, tail.count) {
        case ("overview", 0):
            self = .overview
        case ("pick", 0):
            self = .manualSelection
        case ("onboarding", 0):
            self = .onboarding
        case ("browser", 1):
            guard let category = MediaCategory(rawValue: tail[0]) else { return nil }
            self = .browser(category)
        case ("compare", 1):
            guard let category = MediaCategory(rawValue: tail[0]), let item = query["item"], !item.isEmpty
            else { return nil }
            self = .comparison(category, itemID: item)
        case ("settings", 0):
            self = .settings
        case ("compress", 0):
            self = .compressionSetup(nil)
        case ("compress", 1):
            guard let category = MediaCategory(rawValue: tail[0]) else { return nil }
            self = .compressionSetup(category)
        case ("progress", 0):
            self = .compressionRun
        default:
            return nil
        }
    }

    /// Ссылка на маршрут — обратная операция к разбору.
    public var url: URL {
        var components = URLComponents()
        components.scheme = DeepLink.scheme
        switch self {
        case .overview:
            components.host = "overview"
        case .manualSelection:
            components.host = "pick"
        case .onboarding:
            components.host = "onboarding"
        case .browser(let category):
            components.host = "browser"
            components.path = "/\(category.rawValue)"
        case .comparison(let category, let itemID):
            components.host = "compare"
            components.path = "/\(category.rawValue)"
            components.queryItems = [URLQueryItem(name: "item", value: itemID)]
        case .settings:
            components.host = "settings"
        case .compressionSetup(let category):
            components.host = "compress"
            if let category { components.path = "/\(category.rawValue)" }
        case .compressionRun:
            components.host = "progress"
        }
        return components.url!
    }
}

/// Всё, что приложение умеет открыть по ссылке: маршруты и отладочные команды.
public enum DeepLink: Equatable, Sendable {
    case route(AppRoute)
    /// `spacely://debug/state` — печатает текущее состояние `AppFeature` в stdout (только Debug).
    case dumpState

    public static let scheme = AppLink.scheme

    public init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme == Self.scheme
        else { return nil }
        let parts = ([components.host ?? ""] + components.path.split(separator: "/").map(String.init))
            .filter { !$0.isEmpty }
        let query = Dictionary(
            (components.queryItems ?? []).compactMap { item in item.value.map { (item.name, $0) } },
            uniquingKeysWith: { _, last in last }
        )
        self.init(components: parts, query: query)
    }

    /// Принимает и полную ссылку (`spacely://browser/videos`), и короткую запись (`browser/videos`).
    public init?(string: String) {
        let full = string.contains("://") ? string : "\(Self.scheme)://\(string)"
        guard let url = URL(string: full) else { return nil }
        self.init(url: url)
    }

    private init?(components: [String], query: [String: String]) {
        #if DEBUG
            if components == ["debug", "state"] {
                self = .dumpState
                return
            }
        #endif
        guard let route = AppRoute(components: components, query: query) else { return nil }
        self = .route(route)
    }
}
