import Dependencies
import DependenciesMacros
import Foundation

/// The running build, for the debug menu.
///
/// Version, Xcode and SDK come from Info.plist; configuration, commit and date — from `BuildStamp.plist`, which
/// `scripts/build-stamp.sh` writes into the app bundle on every build. Without the stamp (previews, a copied bundle)
/// those fields are `nil`.
public struct BuildInfo: Equatable, Sendable {
    public var version: String
    public var build: String
    public var bundleID: String
    /// `Debug` or `Release`.
    public var configuration: String?
    /// The short hash of `HEAD`.
    public var commit: String?
    /// `nil` on a detached `HEAD`.
    public var branch: String?
    /// The working tree had uncommitted changes, so the build may differ from `commit`.
    public var hasLocalChanges: Bool
    public var date: Date?
    /// `26.0.1 (17A400)`.
    public var xcode: String?
    /// `iphonesimulator26.0`.
    public var sdk: String?
    public var minimumOS: String?

    public init(
        version: String, build: String, bundleID: String, configuration: String? = nil, commit: String? = nil,
        branch: String? = nil, hasLocalChanges: Bool = false, date: Date? = nil, xcode: String? = nil,
        sdk: String? = nil, minimumOS: String? = nil
    ) {
        self.version = version
        self.build = build
        self.bundleID = bundleID
        self.configuration = configuration
        self.commit = commit
        self.branch = branch
        self.hasLocalChanges = hasLocalChanges
        self.date = date
        self.xcode = xcode
        self.sdk = sdk
        self.minimumOS = minimumOS
    }
}

extension BuildInfo {
    init(info: [String: Any], stamp: [String: Any]) {
        func string(_ dictionary: [String: Any], _ key: String) -> String? {
            (dictionary[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        let xcodeVersion = string(info, "DTXcode").map(Self.xcodeVersion(from:))
        self.init(
            version: string(info, "CFBundleShortVersionString") ?? "—",
            build: string(info, "CFBundleVersion") ?? "—",
            bundleID: string(info, "CFBundleIdentifier") ?? "—",
            configuration: string(stamp, "Configuration"),
            commit: string(stamp, "Commit"),
            branch: string(stamp, "Branch"),
            hasLocalChanges: stamp["HasLocalChanges"] as? Bool ?? false,
            date: stamp["Date"] as? Date,
            xcode: xcodeVersion.map { version in
                string(info, "DTXcodeBuild").map { "\(version) (\($0))" } ?? version
            },
            sdk: string(info, "DTSDKName"),
            minimumOS: string(info, "MinimumOSVersion")
        )
    }

    /// `DTXcode` packs the version into four digits: `2601` → `26.0.1`, `1640` → `16.4`.
    static func xcodeVersion(from code: String) -> String {
        let digits = Array(code)
        guard digits.count == 4, digits.allSatisfy(\.isNumber), let major = Int(String(digits[0...1])) else {
            return code
        }
        let version = "\(major).\(digits[2])"
        return digits[3] == "0" ? version : "\(version).\(digits[3])"
    }

    /// Read once: the bundle doesn't change while the app runs.
    static let main: BuildInfo = {
        let stamp = Bundle.main.url(forResource: "BuildStamp", withExtension: "plist")
            .flatMap { NSDictionary(contentsOf: $0) as? [String: Any] }
        return BuildInfo(info: Bundle.main.infoDictionary ?? [:], stamp: stamp ?? [:])
    }()

    public static let preview = BuildInfo(
        version: "1.0.0", build: "42", bundleID: "app.spacely.Spacely", configuration: "Debug", commit: "a745197",
        branch: "main", hasLocalChanges: true, date: Date(timeIntervalSince1970: 1_795_000_000),
        xcode: "26.0.1 (17A400)", sdk: "iphonesimulator26.0", minimumOS: "17.0"
    )
}

@DependencyClient
public struct BuildInfoClient: Sendable {
    public var current: @Sendable () -> BuildInfo = { .preview }
}

extension BuildInfoClient: TestDependencyKey {
    /// Reading is harmless: tests get the fixed `preview`.
    public static let testValue = BuildInfoClient(current: { .preview })

    public static let previewValue = BuildInfoClient(current: { .preview })

    public static let live = BuildInfoClient(current: { .main })
}

extension DependencyValues {
    public var buildInfo: BuildInfoClient {
        get { self[BuildInfoClient.self] }
        set { self[BuildInfoClient.self] = newValue }
    }
}
