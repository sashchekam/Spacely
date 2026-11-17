import AppFeature
import UIKit

/// Быстрые действия на иконке приложения (долгое нажатие): «Сжать видео», «Выбрать вручную» и т. д.
///
/// Сами действия — `UIApplicationShortcutItems` в `Project.swift`, тип каждого — ссылка `AppRoute`
/// (`spacely://browser/videos`). Работающее приложение получает действие в `windowScene(_:performActionFor:)`,
/// запущенное им — при подключении сцены. Сцену SwiftUI создаёт сам, `SceneDelegate` получает только эти вызовы.
enum QuickActions {
    @discardableResult
    static func perform(_ item: UIApplicationShortcutItem) -> Bool {
        guard case .route(let route)? = DeepLink(string: item.type) else {
            print("[Spacely] Неизвестное быстрое действие: \(item.type)")
            return false
        }
        SpacelyApp.store.send(.deepLink(.route(route)))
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
        // Запуск с иконки: и для новой сессии сцены, и для восстановленной (`configurationForConnecting` у неё
        // не вызывается).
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
