import ProjectDescription

/// Слой модуля — определяет папку и набор build settings.
public enum Layer: String, Sendable {
    /// Логика без UI: доменные типы, движки, PhotoKit, SwiftData.
    case core = "Core"
    /// Переиспользуемые UI-компоненты без бизнес-логики.
    case ui = "UI"
    /// Экраны на TCA: редьюсер + View.
    case feature = "Features"
    /// Вспомогательный код только для тестов.
    case testing = "Testing"
}

/// Внешние зависимости из `Tuist/Package.swift`.
public enum External: String, Sendable {
    case composableArchitecture = "ComposableArchitecture"
    case dependencies = "Dependencies"
    case dependenciesMacros = "DependenciesMacros"
    case dependenciesTestSupport = "DependenciesTestSupport"
    /// swift-sharing (приходит вместе с TCA): `@Shared` для настроек пользователя.
    case sharing = "Sharing"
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

/// Все модули приложения. Граф зависимостей описан только здесь.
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
    /// Снимок сумм для виджетов в общем контейнере App Group: пишет приложение, читает расширение виджетов.
    case widgetData = "WidgetData"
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
    /// Корневой редьюсер: навигация между фичами, маршруты и deep links.
    case appFeature = "AppFeature"
    // Testing
    case testSupport = "TestSupport"

    public var name: String { rawValue }

    public var layer: Layer {
        switch self {
        case .spacelyCore, .persistence, .photoLibrary, .libraryScanner,
            .photoCompressor, .videoCompressor, .libraryWriter, .compressionQueue, .widgetData:
            .core
        case .designSystem:
            .ui
        case .onboardingFeature, .overviewFeature, .mediaBrowserFeature,
            .compressionSetupFeature, .compressionRunFeature, .comparisonFeature, .settingsFeature,
            .appFeature:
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
        case .designSystem:
            []
        case .onboardingFeature, .overviewFeature, .mediaBrowserFeature,
            .compressionSetupFeature, .compressionRunFeature, .comparisonFeature, .settingsFeature:
            [.module(.spacelyCore), .module(.designSystem), .external(.composableArchitecture)]
        case .appFeature:
            // Единственная фича, которая знает о других фичах.
            [.module(.spacelyCore), .module(.designSystem), .external(.composableArchitecture)]
                + Module.allCases.filter { $0.layer == .feature && $0 != .appFeature }.map { .module($0) }
        case .testSupport:
            // Persistence — ради общего SwiftData-контейнера тестов (`TestContainer`).
            [.module(.spacelyCore), .module(.persistence), .external(.dependencies)]
        }
    }

    /// Есть ли у модуля `Resources/` (строки, ассеты).
    public var hasResources: Bool {
        switch layer {
        case .ui, .feature: true
        // CompressionQueue — подписи системного индикатора фоновой задачи.
        case .core: self == .spacelyCore || self == .compressionQueue
        case .testing: false
        }
    }

    public var hasTests: Bool { layer != .testing }

    var path: String { "Modules/\(layer.rawValue)/\(name)" }

    var bundleId: String { "\(Constants.bundleId).\(name)" }

    /// MainActor по умолчанию — только в DesignSystem (чистый SwiftUI).
    /// TCA-фичи остаются без изоляции по умолчанию: макрос `@Reducer` с ней не компилируется
    /// («circular reference»), а View и так изолированы на MainActor через протокол `View`.
    var settings: Settings {
        var base: SettingsDictionary = [:]
        if layer == .ui {
            base["SWIFT_DEFAULT_ACTOR_ISOLATION"] = "MainActor"
        }
        if layer == .testing {
            // TestSupport импортирует Testing/XCTest.
            base["ENABLE_TESTING_SEARCH_PATHS"] = "YES"
        }
        return .settings(base: base)
    }
}

extension Module {
    /// Фреймворк модуля + тестовый таргет.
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
                    dependencies: testDependencies.map(\.targetDependency),
                    settings: settings
                )
            )
        }
        return targets
    }

    /// Тесты видят сам модуль, его прямые зависимости, `SpacelyCore` и `TestSupport`.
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
