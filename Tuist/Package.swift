// swift-tools-version: 6.0
import PackageDescription

#if TUIST
    import struct ProjectDescription.PackageSettings

    let packageSettings = PackageSettings(
        // Все внешние зависимости — статические фреймворки (как и наши модули),
        // чтобы в приложении была ровно одна копия TCA и swift-dependencies.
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
