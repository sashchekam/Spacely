import AppFeature
import SpacelyCore
import UIKit
import os

/// Home Screen quick actions.
///
/// The actions are `UIApplicationShortcutItems` in `Project.swift`; each type is an `AppRoute` link
/// (`spacely://browser/videos`). A running app gets the action in `windowScene(_:performActionFor:)`, a launching one —
/// when the scene connects. SwiftUI creates the scene itself; `SceneDelegate` only receives these calls.
enum QuickActions {
    @discardableResult
    static func perform(_ item: UIApplicationShortcutItem) -> Bool {
        guard case .route(let route)? = DeepLink(string: item.type) else {
            Logger.navigation.error("Unknown quick action: \(item.type, privacy: .public)")
            return false
        }
        SpacelyApp.store.send(.deepLink(.route(route), source: .quickAction))
        return true
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
        _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
    ) {
        // Covers both new and restored scene sessions (`configurationForConnecting` isn't called for restored ones).
        if let item = connectionOptions.shortcutItem {
            QuickActions.perform(item)
        }
    }

    func windowScene(
        _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(QuickActions.perform(shortcutItem))
    }
}
