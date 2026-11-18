import Foundation

/// Interface languages: the same list as `Constants.localizations` in the Tuist manifest.
///
/// `rawValue` is the `.lproj` localization, written to `AppleLanguages`; don't change.
public enum AppLanguage: String, CaseIterable, Codable, Hashable, Sendable {
    case russian = "ru"
    case english = "en"
    case spanish = "es"
    case german = "de"
    case french = "fr"
    case simplifiedChinese = "zh-Hans"

    /// When none of the user's languages is supported. It's also the development region, so the system falls back to
    /// it on its own.
    public static let fallback: AppLanguage = .english

    /// Written in the language itself, so that anyone finds theirs whatever the current interface language.
    public var nativeName: String {
        switch self {
        case .russian: "Русский"
        case .english: "English"
        case .spanish: "Español"
        case .german: "Deutsch"
        case .french: "Français"
        case .simplifiedChinese: "简体中文"
        }
    }

    /// Matches a BCP 47 tag from the preferred languages (`en-GB`, `zh-Hans-CN`, `es-419`) by language and script:
    /// `zh-Hant-TW` isn't Simplified Chinese.
    public init?(matching identifier: String) {
        let language = Self.maximal(identifier)
        guard
            let match = Self.allCases.first(where: { candidate in
                let candidate = Self.maximal(candidate.rawValue)
                return candidate.languageCode == language.languageCode && candidate.script == language.script
            })
        else { return nil }
        self = match
    }

    /// The first supported language from the list, as the system picks a localization; `fallback` if there's none.
    public static func preferred(from identifiers: [String]) -> AppLanguage {
        identifiers.lazy.compactMap(AppLanguage.init(matching:)).first ?? fallback
    }

    /// `base` with this language: numbers and dates keep the user's region.
    public func locale(region base: Locale = .current) -> Locale {
        var language = Locale.Language.Components(identifier: rawValue)
        language.region = base.region
        var components = Locale.Components(locale: base)
        components.languageComponents = language
        return Locale(components: components)
    }

    private static func maximal(_ identifier: String) -> Locale.Language {
        Locale.Language(identifier: Locale.Language(identifier: identifier).maximalIdentifier)
    }
}
