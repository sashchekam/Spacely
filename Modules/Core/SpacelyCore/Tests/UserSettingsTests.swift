import Foundation
import Testing

@testable import SpacelyCore

struct UserSettingsTests {
    @Test func codableRoundTrip() throws {
        var settings = UserSettings(preset: .maximum, removesLocation: true, browserColumns: .five)
        settings.exclusions.set(.cinematic, active: false)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(UserSettings.self, from: data) == settings)
    }

    /// A previous version's file without columns: three columns, other settings intact.
    @Test func fileWithoutColumnsKeepsOtherSettings() throws {
        let json = Data(#"{"preset": "maximum", "removesLocation": true}"#.utf8)
        let settings = try JSONDecoder().decode(UserSettings.self, from: json)
        #expect(settings.browserColumns == .three)
        #expect(settings.preset == .maximum)
        #expect(settings.removesLocation)
    }

    /// An unknown column count (e.g. a removed option) decodes to the default.
    @Test func unknownColumnsFallBackToDefault() throws {
        let json = Data(#"{"browserColumns": 7, "preset": "maximum"}"#.utf8)
        let settings = try JSONDecoder().decode(UserSettings.self, from: json)
        #expect(settings.browserColumns == .default)
        #expect(settings.preset == .maximum)
    }

    @Test func columnsAndConsentDoNotAffectEstimates() {
        let settings = UserSettings()
        let columns = UserSettings(browserColumns: .four)
        let consent = UserSettings(sharesAnalytics: false)
        let preset = UserSettings(preset: .maximum, browserColumns: .four)
        #expect(columns.forEstimates == settings.forEstimates)
        #expect(consent.forEstimates == settings.forEstimates)
        #expect(preset.forEstimates != settings.forEstimates)
    }

    /// A file saved before the setting existed: statistics are shared, as for a new install.
    @Test func missingConsentDecodesAsShared() throws {
        let settings = try JSONDecoder().decode(UserSettings.self, from: Data(#"{"preset": "maximum"}"#.utf8))
        #expect(settings.sharesAnalytics)
    }
}
