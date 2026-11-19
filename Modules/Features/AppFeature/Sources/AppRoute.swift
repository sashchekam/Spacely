import DebugMenuFeature
import Foundation
import SpacelyCore

/// A screen that can be opened by a `spacely://…` link or the `-SpacelyRoute …` launch argument.
///
/// Each route fully defines the navigation state, so the result doesn't depend on what was open before.
/// It's the main way to jump to a screen during development:
///
/// | Link | Screen |
/// | --- | --- |
/// | `spacely://overview` | Overview |
/// | `spacely://pick` | Overview with manual selection (`PhotosPicker`) |
/// | `spacely://onboarding` | Onboarding |
/// | `spacely://browser/videos` | Category list (`videos`, `large-videos`, `raw`, `screenshots`, `photos`) |
/// | `spacely://compare/videos?item=<localIdentifier>` | Before/after comparison over the category list |
/// | `spacely://settings` | Settings |
/// | `spacely://compress` | Compression setup for a manual selection |
/// | `spacely://compress/videos` | Compression setup over the category list |
/// | `spacely://progress` | Compression progress and result |
/// | `spacely://debug` | Debug menu (Debug builds only) |
/// | `spacely://debug/remote-config` | Remote config parameters in the debug menu |
/// | `spacely://debug/remote-config?key=demo_limit` | A parameter and its override |
/// | `spacely://debug/analytics` | Analytics journal in the debug menu |
///
/// Home Screen quick actions (`UIApplicationShortcutItems` in `Project.swift`) are links too.
public enum AppRoute: Equatable, Sendable {
    case overview
    /// `PhotosPicker` on the overview, if there's library access.
    case manualSelection
    case onboarding
    case browser(MediaCategory)
    case comparison(MediaCategory, itemID: String)
    case settings
    case compressionSetup(MediaCategory?)
    case compressionRun
    /// Parsed only in Debug builds. `nil`: the menu itself.
    case debugMenu(DebugMenuFeature.Screen?)

    /// `["browser", "videos"]` + query.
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
        #if DEBUG
            case ("debug", 0):
                self = .debugMenu(nil)
            case ("debug", 1) where tail[0] == "remote-config":
                self = .debugMenu(query["key"].map(DebugMenuFeature.Screen.remoteConfigKey) ?? .remoteConfig)
            case ("debug", 1) where tail[0] == "analytics":
                self = .debugMenu(.analytics)
        #endif
        default:
            return nil
        }
    }

    /// The inverse of parsing.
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
        case .debugMenu(let screen):
            components.host = "debug"
            switch screen {
            case nil:
                break
            case .remoteConfig:
                components.path = "/remote-config"
            case .remoteConfigKey(let name):
                components.path = "/remote-config"
                components.queryItems = [URLQueryItem(name: "key", value: name)]
            case .analytics:
                components.path = "/analytics"
            }
        }
        return components.url!
    }
}

/// Routes and debug commands.
public enum DeepLink: Equatable, Sendable {
    case route(AppRoute)
    /// `spacely://debug/state` prints the current `AppFeature` state to stdout (Debug only).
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

    /// Accepts both a full link (`spacely://browser/videos`) and a short form (`browser/videos`).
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
