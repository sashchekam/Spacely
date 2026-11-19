import FirebaseCore
import Foundation

/// The process's single `FirebaseApp`, shared by Remote Config and Analytics.
///
/// Needs `App/Resources/GoogleService-Info.plist` from the Firebase console, registered for the app's bundle ID, and
/// `-ObjC` in the app's linker flags: Firebase registers its components in `+load`, which the linker drops from a
/// static library otherwise.
public enum FirebaseSetup {
    /// Configures Firebase from `GoogleService-Info.plist`; `false` without it (`FirebaseApp.configure` would crash):
    /// remote config runs on the defaults, analytics only fills the journal. Call before launching finishes: Firebase
    /// logs an error if it isn't configured by then.
    @discardableResult
    public static func configure() -> Bool {
        isConfigured
    }

    /// Kept here: a second `FirebaseApp.configure()` throws, and `FirebaseApp.app()` logs an error before the first one.
    private static let isConfigured: Bool = {
        guard Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist") != nil else { return false }
        FirebaseApp.configure()
        return true
    }()
}
