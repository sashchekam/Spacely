import Dependencies
import DependenciesMacros
import Foundation

/// The interface language. iOS picks the localization once, at launch, so a new choice applies from the next launch.
///
/// Not a field of `UserSettings`: the choice is the app's own `AppleLanguages`, the key the system per-app setting
/// (Settings → Spacely → Language) writes too, so the two never disagree.
@DependencyClient
public struct LanguageClient: Sendable {
    /// The language of the running process.
    public var current: @Sendable () -> AppLanguage = { .fallback }
    /// `nil`: follow the system languages.
    public var selected: @Sendable () -> AppLanguage? = { nil }
    public var select: @Sendable (AppLanguage?) -> Void
    /// What the system languages give without a choice in the app.
    public var system: @Sendable () -> AppLanguage = { .fallback }
    /// Terminates the app: it can't restart itself, the user opens it again.
    public var quit: @Sendable () -> Void
}

extension LanguageClient: TestDependencyKey {
    /// Reads are harmless and answer Russian, like the tests' process; changing the language must be stubbed.
    public static let testValue: LanguageClient = {
        var client = LanguageClient()
        client.current = { .russian }
        client.selected = { nil }
        client.system = { .russian }
        return client
    }()

    /// The choice is kept in memory, quitting does nothing.
    public static var previewValue: LanguageClient {
        let selection = LockIsolated<AppLanguage?>(nil)
        return LanguageClient(
            current: { .russian },
            selected: { selection.value },
            select: { language in selection.setValue(language) },
            system: { .russian },
            quit: { }
        )
    }

    public static let live: LanguageClient = {
        let key = "AppleLanguages"
        return LanguageClient(
            current: {
                Bundle.main.preferredLocalizations.first.flatMap(AppLanguage.init(matching:)) ?? .fallback
            },
            selected: {
                // The app's own domain: `UserDefaults.standard` would also return the system list from the global one.
                let domain = Bundle.main.bundleIdentifier.flatMap(UserDefaults.standard.persistentDomain(forName:))
                return (domain?[key] as? [String])?.first.flatMap(AppLanguage.init(matching:))
            },
            select: { language in
                if let language {
                    UserDefaults.standard.set([language.rawValue], forKey: key)
                } else {
                    UserDefaults.standard.removeObject(forKey: key)
                }
            },
            system: {
                // The global domain: `Locale.preferredLanguages` already has the app's choice. `UserDefaults` doesn't
                // read the global domain in the sandbox, CFPreferences does.
                let global = CFPreferencesCopyAppValue(key as CFString, kCFPreferencesAnyApplication)
                return AppLanguage.preferred(from: global as? [String] ?? Locale.preferredLanguages)
            },
            quit: {
                // The new language must reach the disk before the process ends.
                UserDefaults.standard.synchronize()
                exit(0)
            }
        )
    }()
}

extension DependencyValues {
    public var language: LanguageClient {
        get { self[LanguageClient.self] }
        set { self[LanguageClient.self] = newValue }
    }
}
