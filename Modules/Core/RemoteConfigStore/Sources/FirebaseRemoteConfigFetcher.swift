import FirebaseCore
import FirebaseRemoteConfig
import Foundation
import SpacelyCore

/// Firebase Remote Config. Needs `App/Resources/GoogleService-Info.plist` from the Firebase console, registered for the
/// app's bundle ID, and `-ObjC` in the app's linker flags: Firebase registers Remote Config in `+load`, which the linker
/// drops from a static library otherwise, and `RemoteConfig.remoteConfig()` then returns `nil`.
public struct FirebaseRemoteConfigFetcher: RemoteConfigFetcher {
    private let minimumFetchInterval: TimeInterval

    /// Configures Firebase from `GoogleService-Info.plist`; `false` without it (`FirebaseApp.configure` would crash),
    /// and the app runs on the defaults. Call before launching finishes: Firebase logs an error if it isn't configured
    /// by then.
    @discardableResult
    public static func configureFirebase() -> Bool {
        isConfigured
    }

    /// Kept here: a second `FirebaseApp.configure()` throws, and `FirebaseApp.app()` logs an error before the first one.
    private static let isConfigured: Bool = {
        guard Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil else { return false }
        FirebaseApp.configure()
        return true
    }()

    /// `nil` without `GoogleService-Info.plist`.
    ///
    /// - Parameter minimumFetchInterval: How long a fetch is served from Firebase's cache, s.
    public init?(minimumFetchInterval: TimeInterval) {
        guard Self.configureFirebase() else { return nil }
        let settings = RemoteConfigSettings()
        settings.minimumFetchInterval = minimumFetchInterval
        settings.fetchTimeout = 15
        RemoteConfig.remoteConfig().configSettings = settings
        self.minimumFetchInterval = minimumFetchInterval
    }

    public func fetch(force: Bool) async throws -> RemoteConfigFetch {
        let config = RemoteConfig.remoteConfig()
        // Before the first fetch Firebase loads its cache from disk; activating earlier could lose it.
        try await config.ensureInitialized()
        _ = try await config.fetch(withExpirationDuration: force ? 0 : minimumFetchInterval)
        _ = try await config.activate()
        var values: [String: String] = [:]
        for name in config.allKeys(from: .remote) {
            values[name] = config.configValue(forKey: name).stringValue
        }
        return RemoteConfigFetch(values: values, fetchedAt: config.lastFetchTime ?? Date())
    }
}
