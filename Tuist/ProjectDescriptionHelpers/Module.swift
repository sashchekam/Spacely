import ProjectDescription

/// Defines the module's directory and build settings.
public enum Layer: String, Sendable {
    case core = "Core"
    case ui = "UI"
    case feature = "Features"
    case testing = "Testing"
}

public enum External: String, Sendable {
    case composableArchitecture = "ComposableArchitecture"
    case dependencies = "Dependencies"
    case dependenciesMacros = "DependenciesMacros"
    case dependenciesTestSupport = "DependenciesTestSupport"
    /// Comes with TCA.
    case sharing = "Sharing"
    case firebaseCore = "FirebaseCore"
    case firebaseRemoteConfig = "FirebaseRemoteConfig"
    /// Imported as `FirebaseAnalytics`. Unlike the `FirebaseAnalytics` product, it links neither the IDFA support
    /// (`GoogleAppMeasurementIdentitySupport`) nor Google Ads on-device conversion.
    case firebaseAnalyticsCore = "FirebaseAnalyticsCore"
}

public enum ModuleDependency: Equatable, Sendable {
    case module(Module)
    case external(External)

    var targetDependency: TargetDependency {
        switch self {
        case .module(let module): .target(name: module.name)
        case .external(let external): .external(name: external.rawValue)
        }
    }
}

/// The dependency graph is defined only here.
public enum Module: String, CaseIterable, Sendable {
    // Core
    case spacelyCore = "SpacelyCore"
    case persistence = "Persistence"
    case photoLibrary = "PhotoLibrary"
    case libraryScanner = "LibraryScanner"
    case photoCompressor = "PhotoCompressor"
    case videoCompressor = "VideoCompressor"
    case libraryWriter = "LibraryWriter"
    case compressionQueue = "CompressionQueue"
    case widgetData = "WidgetData"
    /// Firebase Remote Config and Analytics behind `RemoteConfigClient` and `AnalyticsClient`; the only module that
    /// links Firebase.
    case firebaseServices = "FirebaseServices"
    // UI
    case designSystem = "DesignSystem"
    // Features
    case onboardingFeature = "OnboardingFeature"
    case overviewFeature = "OverviewFeature"
    case mediaBrowserFeature = "MediaBrowserFeature"
    case compressionSetupFeature = "CompressionSetupFeature"
    case compressionRunFeature = "CompressionRunFeature"
    case comparisonFeature = "ComparisonFeature"
    case settingsFeature = "SettingsFeature"
    case debugMenuFeature = "DebugMenuFeature"
    case appFeature = "AppFeature"
    // Testing
    case testSupport = "TestSupport"

    public var name: String { rawValue }

    public var layer: Layer {
        switch self {
        case .spacelyCore, .persistence, .photoLibrary, .libraryScanner,
            .photoCompressor, .videoCompressor, .libraryWriter, .compressionQueue, .widgetData, .firebaseServices:
            .core
        case .designSystem:
            .ui
        case .onboardingFeature, .overviewFeature, .mediaBrowserFeature,
            .compressionSetupFeature, .compressionRunFeature, .comparisonFeature, .settingsFeature,
            .debugMenuFeature, .appFeature:
            .feature
        case .testSupport:
            .testing
        }
    }

    public var dependencies: [ModuleDependency] {
        switch self {
        case .spacelyCore:
            [.external(.dependencies), .external(.dependenciesMacros), .external(.sharing)]
        case .persistence, .photoLibrary, .photoCompressor, .videoCompressor, .libraryWriter, .widgetData:
            [.module(.spacelyCore)]
        case .libraryScanner:
            [.module(.spacelyCore), .module(.persistence), .module(.photoLibrary)]
        case .compressionQueue:
            [.module(.spacelyCore), .module(.persistence)]
        case .firebaseServices:
            [
                .module(.spacelyCore), .external(.dependencies), .external(.firebaseCore),
                .external(.firebaseRemoteConfig), .external(.firebaseAnalyticsCore),
            ]
        case .designSystem:
            []
        case .onboardingFeature, .overviewFeature, .mediaBrowserFeature,
            .compressionSetupFeature, .compressionRunFeature, .comparisonFeature, .settingsFeature,
            .debugMenuFeature:
            [.module(.spacelyCore), .module(.designSystem), .external(.composableArchitecture)]
        case .appFeature:
            // The only feature that knows about other features.
            [.module(.spacelyCore), .module(.designSystem), .external(.composableArchitecture)]
                + Module.allCases.filter { $0.layer == .feature && $0 != .appFeature }.map { .module($0) }
        case .testSupport:
            // Persistence for the shared SwiftData test container (`TestContainer`).
            [.module(.spacelyCore), .module(.persistence), .external(.dependencies)]
        }
    }

    public var hasResources: Bool {
        switch layer {
        case .ui, .feature: true
        // CompressionQueue: labels of the system background task indicator.
        case .core: self == .spacelyCore || self == .compressionQueue
        case .testing: false
        }
    }

    public var hasTests: Bool { layer != .testing }

    var path: String { "Modules/\(layer.rawValue)/\(name)" }

    var bundleId: String { "\(Constants.bundleId).\(name)" }

    /// MainActor by default only in DesignSystem (pure SwiftUI). TCA features stay without default isolation:
    /// `@Reducer` doesn't compile with it ("circular reference"), and views are MainActor-isolated via the `View`
    /// protocol anyway.
    var settings: Settings {
        var base: SettingsDictionary = [:]
        if layer == .ui {
            base["SWIFT_DEFAULT_ACTOR_ISOLATION"] = "MainActor"
        }
        if layer == .testing {
            // TestSupport imports Testing/XCTest.
            base["ENABLE_TESTING_SEARCH_PATHS"] = "YES"
        }
        return .settings(base: base)
    }
}

extension Module {
    public var targets: [Target] {
        var targets: [Target] = [
            .target(
                name: name,
                destinations: Constants.destinations,
                product: .staticFramework,
                bundleId: bundleId,
                deploymentTargets: Constants.deploymentTargets,
                infoPlist: .default,
                sources: ["\(path)/Sources/**"],
                resources: hasResources ? ["\(path)/Resources/**"] : nil,
                dependencies: dependencies.map(\.targetDependency),
                settings: settings
            )
        ]
        if hasTests {
            targets.append(
                .target(
                    name: "\(name)Tests",
                    destinations: Constants.destinations,
                    product: .unitTests,
                    bundleId: "\(bundleId).tests",
                    deploymentTargets: Constants.deploymentTargets,
                    infoPlist: .default,
                    sources: ["\(path)/Tests/**"],
                    resources: self == .spacelyCore ? ["docs/analytics/events.json"] : nil,
                    dependencies: testDependencies.map(\.targetDependency),
                    settings: settings
                )
            )
        }
        return targets
    }

    /// The module itself, its direct dependencies, `SpacelyCore` and `TestSupport`.
    var testDependencies: [ModuleDependency] {
        var deps: [ModuleDependency] = [.module(self), .module(.testSupport)]
        for dependency in dependencies + [.module(.spacelyCore)] where dependency != .module(self) {
            if !deps.contains(dependency) {
                deps.append(dependency)
            }
        }
        if layer == .feature, !deps.contains(.external(.composableArchitecture)) {
            deps.append(.external(.composableArchitecture))
        }
        return deps
    }

}
