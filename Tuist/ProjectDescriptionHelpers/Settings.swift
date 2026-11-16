import ProjectDescription

/// Общие константы проекта.
public enum Constants {
    public static let appName = "Spacely"
    /// Временный Bundle ID (см. «Открытые вопросы» в PLAN.md). Меняется только здесь.
    public static let bundleId = "app.spacely.Spacely"
    public static let destinations: Destinations = [.iPhone, .iPad]
    public static let deploymentTargets: DeploymentTargets = .iOS("17.0")
    public static let developmentRegion = "ru"
    /// Схема для deep links: `spacely://browser/videos`.
    public static let urlScheme = "spacely"
}

extension SettingsDictionary {
    /// Настройки уровня проекта — действуют на все наши таргеты.
    static let projectBase: SettingsDictionary = [
        "SWIFT_VERSION": "6.0",
        "SWIFT_STRICT_CONCURRENCY": "complete",
        "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
        "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
        "SWIFT_EMIT_LOC_STRINGS": "YES",
        "ENABLE_MODULE_VERIFIER": "NO",
        "DEAD_CODE_STRIPPING": "YES",
    ]
}

extension Settings {
    /// Настройки проекта: общий словарь + xcconfig (подпись подключается из него через `#include?`).
    public static var project: Settings {
        .settings(
            base: .projectBase,
            configurations: [
                .debug(name: .debug, xcconfig: "Configurations/Base.xcconfig"),
                .release(name: .release, xcconfig: "Configurations/Base.xcconfig"),
            ]
        )
    }
}
