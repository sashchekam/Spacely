import ProjectDescription

public enum Constants {
    public static let appName = "Spacely"
    /// Provisional (see "Open questions" in PLAN.md). Changed only here.
    public static let bundleId = "app.spacely.Spacely"
    public static let destinations: Destinations = [.iPhone, .iPad]
    public static let deploymentTargets: DeploymentTargets = .iOS("17.0")
    public static let developmentRegion = "ru"
    public static let urlScheme = "spacely"
    /// Reaches the code via the `SpacelyAppGroup` Info.plist key (`WidgetSnapshotStore.shared`).
    public static let appGroup = "group.\(bundleId)"
    public static let appGroupInfoKey = "SpacelyAppGroup"
}

extension SettingsDictionary {
    /// Applies to all our targets.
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
    /// The shared dictionary + xcconfig (signing is included from it via `#include?`).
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
