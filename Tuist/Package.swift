// swift-tools-version: 6.1
import PackageDescription

#if TUIST
    import struct ProjectDescription.PackageSettings

    let packageSettings = PackageSettings(
        // All external dependencies are static frameworks, like our modules, so the app has exactly one copy of TCA and
        // swift-dependencies.
        baseProductType: .staticFramework
    )
#endif

let package = Package(
    name: "SpacelyDependencies",
    dependencies: [
        // ComposableArchitecture2Deprecations warns about APIs that TCA 2.0 removes, so new code stays 2.0-ready.
        // For a migration pass after a TCA update also add "ComposableArchitecture2DeprecationOverloads": it catches
        // more (e.g. scoping to `\.destination` instead of `\.$destination`) but slows down type checking.
        .package(
            url: "https://github.com/pointfreeco/swift-composable-architecture",
            from: "1.26.2",
            traits: ["ComposableArchitecture2Deprecations"]
        ),
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.17.2"),
        // Remote Config and Analytics (FirebaseAnalyticsCore: no IDFA, no ads attribution), module FirebaseServices only.
        // 13.x requires Xcode 26.2.
        .package(url: "https://github.com/firebase/firebase-ios-sdk", from: "12.19.3"),
    ]
)
