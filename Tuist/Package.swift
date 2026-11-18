// swift-tools-version: 6.0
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
        .package(url: "https://github.com/pointfreeco/swift-composable-architecture", from: "1.26.2"),
        .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.17.2"),
    ]
)
