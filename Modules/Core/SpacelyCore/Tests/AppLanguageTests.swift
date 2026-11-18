import Foundation
import Testing

@testable import SpacelyCore

struct AppLanguageTests {
    @Test(arguments: [
        ("en-US", AppLanguage.english),
        ("en-GB", .english),
        ("ru-BY", .russian),
        ("es-419", .spanish),
        ("de-CH", .german),
        ("fr-CA", .french),
        ("zh-Hans-CN", .simplifiedChinese),
        ("zh-CN", .simplifiedChinese),
    ])
    func matchesRegionalVariants(identifier: String, language: AppLanguage) {
        #expect(AppLanguage(matching: identifier) == language)
    }

    @Test(arguments: ["zh-Hant-TW", "zh-HK", "pt-BR", "it"])
    func doesNotMatchUnsupportedLanguages(identifier: String) {
        #expect(AppLanguage(matching: identifier) == nil)
    }

    @Test func takesTheFirstSupportedPreferredLanguage() {
        #expect(AppLanguage.preferred(from: ["it-IT", "zh-Hant-TW", "fr-FR", "en-US"]) == .french)
    }

    @Test func fallsBackToEnglish() {
        #expect(AppLanguage.preferred(from: ["it-IT", "pt-BR"]) == .english)
        #expect(AppLanguage.preferred(from: []) == .english)
    }

    @Test func localeKeepsTheRegion() {
        let locale = AppLanguage.simplifiedChinese.locale(region: Locale(identifier: "en_US"))
        #expect(locale.language.languageCode == .chinese)
        #expect(locale.language.script == .hanSimplified)
        #expect(locale.region == .unitedStates)
    }
}
