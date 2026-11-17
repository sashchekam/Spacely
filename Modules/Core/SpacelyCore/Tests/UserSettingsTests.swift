import Foundation
import Testing

@testable import SpacelyCore

/// Файл настроек (`UserSettings.json`) читается и сохраняется без потерь при добавлении новых полей.
struct UserSettingsTests {
    @Test func codableRoundTrip() throws {
        var settings = UserSettings(preset: .maximum, removesLocation: true, browserColumns: .five)
        settings.exclusions.set(.cinematic, active: false)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(UserSettings.self, from: data) == settings)
    }

    /// Файл предыдущей версии — без колонок: сетка в три колонки, остальные настройки не теряются.
    @Test func fileWithoutColumnsKeepsOtherSettings() throws {
        let json = Data(#"{"preset": "maximum", "removesLocation": true}"#.utf8)
        let settings = try JSONDecoder().decode(UserSettings.self, from: json)
        #expect(settings.browserColumns == .three)
        #expect(settings.preset == .maximum)
        #expect(settings.removesLocation)
    }

    /// Неизвестное число колонок (например, убранный вариант) читается значением по умолчанию.
    @Test func unknownColumnsFallBackToDefault() throws {
        let json = Data(#"{"browserColumns": 7, "preset": "maximum"}"#.utf8)
        let settings = try JSONDecoder().decode(UserSettings.self, from: json)
        #expect(settings.browserColumns == .default)
        #expect(settings.preset == .maximum)
    }

    /// Колонки — оформление: по `ignoringLayout` такие настройки совпадают, а смена пресета — нет.
    @Test func columnsDoNotAffectEstimates() {
        let settings = UserSettings()
        let columns = UserSettings(browserColumns: .four)
        let preset = UserSettings(preset: .maximum, browserColumns: .four)
        #expect(columns.ignoringLayout == settings.ignoringLayout)
        #expect(preset.ignoringLayout != settings.ignoringLayout)
    }
}
