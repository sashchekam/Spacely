import ProjectDescription
import ProjectDescriptionHelpers

/// Быстрые действия на иконке (долгое нажатие) — главное с обзора: категории и «Выбрать вручную». Тип действия —
/// ссылка `AppRoute`, её открывает `QuickActions` в приложении. Система показывает не больше четырёх.
let quickActions: [Plist.Value] = [
    quickAction("Сжать видео", symbol: "video", route: "browser/videos"),
    quickAction("Сжать скриншоты", symbol: "camera.viewfinder", route: "browser/screenshots"),
    quickAction("Сжать фото", symbol: "photo", route: "browser/photos"),
    quickAction("Выбрать вручную", symbol: "plus", route: "pick"),
]

func quickAction(_ title: String, symbol: String, route: String) -> Plist.Value {
    .dictionary([
        "UIApplicationShortcutItemType": .string("\(Constants.urlScheme)://\(route)"),
        "UIApplicationShortcutItemTitle": .string(title),
        "UIApplicationShortcutItemIconSymbolName": .string(symbol),
    ])
}

/// Общее для приложения и расширения виджетов: версия (у встроенного расширения она должна совпадать)
/// и App Group — приложение кладёт туда снимок сумм (`WidgetSnapshotStore`), виджет его читает.
let sharedSettings: SettingsDictionary = [
    "MARKETING_VERSION": "0.1.0",
    "CURRENT_PROJECT_VERSION": "1",
    "SPACELY_APP_GROUP": .string(Constants.appGroup),
]

/// Файл в репозитории, а не `.dictionary`: сгенерированный Tuist переписывает при каждом `tuist generate`,
/// и сборка, которая в это время идёт, падает («Entitlements file … was modified during the build»).
/// Идентификатор группы приходит из `SPACELY_APP_GROUP`.
let appGroupEntitlements: Entitlements = .file(path: "App/AppGroup.entitlements")

let widgetsTargetName = "\(Constants.appName)Widgets"

let appTarget: Target = .target(
    name: Constants.appName,
    destinations: Constants.destinations,
    product: .app,
    bundleId: Constants.bundleId,
    deploymentTargets: Constants.deploymentTargets,
    infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "Spacely",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)",
        "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        "ITSAppUsesNonExemptEncryption": false,
        // Шаблон Tuist ставит armv7 — с ним iOS 26 отказывается запускать приложение.
        "UIRequiredDeviceCapabilities": ["arm64"],
        // Экран запуска повторяет первый кадр сплэша (`LaunchSplash`): фон и знак без текста.
        "UILaunchScreen": [
            "UIColorName": "LaunchBackground",
            "UIImageName": "LaunchMark",
        ],
        "NSPhotoLibraryUsageDescription":
            "Spacely находит в галерее тяжёлые видео и фото и показывает, сколько места можно освободить. Файлы обрабатываются только на устройстве.",
        "NSPhotoLibraryAddUsageDescription":
            "Spacely сохраняет сжатые копии фото и видео в вашу галерею.",
        "BGTaskSchedulerPermittedIdentifiers": [
            "$(PRODUCT_BUNDLE_IDENTIFIER).compression.*"
        ],
        "CFBundleURLTypes": [
            [
                "CFBundleURLName": "$(PRODUCT_BUNDLE_IDENTIFIER)",
                "CFBundleURLSchemes": [.string(Constants.urlScheme)],
            ]
        ],
        "UIApplicationShortcutItems": .array(quickActions),
        Constants.appGroupInfoKey: "$(SPACELY_APP_GROUP)",
    ]),
    sources: ["App/Sources/**"],
    // App/Shared — фирменные цвета, общие с виджетами.
    resources: ["App/Resources/**", "App/Shared/**"],
    entitlements: appGroupEntitlements,
    dependencies: Module.allCases
        .filter { $0.layer != .testing }
        .map { .target(name: $0.name) }
        + [
            .external(name: External.composableArchitecture.rawValue),
            .target(name: widgetsTargetName),
        ],
    settings: .settings(
        base: sharedSettings.merging([
            "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
            "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
            "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
            "TARGETED_DEVICE_FAMILY": "1,2",
        ]) { _, new in new })
)

/// Виджеты домашнего экрана (WidgetKit): «Можно освободить ≈ X» и действия с иконки — те же ссылки, что
/// `quickActions`. Галерею не сканируют: читают снимок сумм, который приложение кладёт в App Group.
/// TCA сюда не линкуется — только доменные типы, снимок и компоненты DesignSystem.
let widgetsTarget: Target = .target(
    name: widgetsTargetName,
    destinations: Constants.destinations,
    product: .appExtension,
    bundleId: "\(Constants.bundleId).widgets",
    deploymentTargets: Constants.deploymentTargets,
    infoPlist: .extendingDefault(with: [
        "CFBundleDisplayName": "Spacely",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)",
        "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        "UIRequiredDeviceCapabilities": ["arm64"],
        "NSExtension": [
            "NSExtensionPointIdentifier": "com.apple.widgetkit-extension"
        ],
        Constants.appGroupInfoKey: "$(SPACELY_APP_GROUP)",
    ]),
    sources: ["App/Widgets/Sources/**"],
    resources: ["App/Widgets/Resources/**", "App/Shared/**"],
    entitlements: appGroupEntitlements,
    dependencies: [
        .target(name: Module.spacelyCore.name),
        .target(name: Module.designSystem.name),
        .target(name: Module.widgetData.name),
    ],
    settings: .settings(
        base: sharedSettings.merging([
            "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
            "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
            "TARGETED_DEVICE_FAMILY": "1,2",
            "APPLICATION_EXTENSION_API_ONLY": "YES",
        ]) { _, new in new })
)

/// UI-тесты: сценарии «открыть экран → нажать → проверить» со скриншотами (scripts/sim.sh uitest).
let uiTestsTarget: Target = .target(
    name: "\(Constants.appName)UITests",
    destinations: Constants.destinations,
    product: .uiTests,
    bundleId: "\(Constants.bundleId).uitests",
    deploymentTargets: Constants.deploymentTargets,
    infoPlist: .default,
    sources: ["App/UITests/**"],
    dependencies: [.target(name: Constants.appName)]
)

/// Интеграционные тесты на настоящей галерее (scripts/sim.sh integration): идут в процессе приложения
/// (TEST_HOST), поэтому видят выданный ему доступ к фото — `simctl privacy grant` на PhotoKit не действует.
let integrationTestsTarget: Target = .target(
    name: "\(Constants.appName)IntegrationTests",
    destinations: Constants.destinations,
    product: .unitTests,
    bundleId: "\(Constants.bundleId).integrationtests",
    deploymentTargets: Constants.deploymentTargets,
    infoPlist: .default,
    sources: ["App/IntegrationTests/**"],
    // Модули уже слинкованы в приложение — Tuist линкует в бандл тестов только TestSupport,
    // остальное берётся из процесса приложения (BUNDLE_LOADER).
    dependencies: [
        .target(name: Constants.appName),
        .target(name: Module.spacelyCore.name),
        .target(name: Module.photoLibrary.name),
        .target(name: Module.libraryWriter.name),
        .target(name: Module.photoCompressor.name),
        .target(name: Module.videoCompressor.name),
        .target(name: Module.persistence.name),
        .target(name: Module.compressionQueue.name),
        .target(name: Module.testSupport.name),
    ]
)

let allTestTargets: [TestableTarget] =
    Module.allCases.filter(\.hasTests).map { "\($0.name)Tests" }
    + ["\(Constants.appName)UITests", "\(Constants.appName)IntegrationTests"]

let project = Project(
    name: Constants.appName,
    options: .options(
        automaticSchemesOptions: .disabled,
        defaultKnownRegions: [Constants.developmentRegion, "Base"],
        developmentRegion: Constants.developmentRegion,
        disableSynthesizedResourceAccessors: true
    ),
    settings: .project,
    targets: [appTarget, widgetsTarget, uiTestsTarget, integrationTestsTarget] + Module.allCases.flatMap(\.targets),
    schemes: [
        .scheme(
            name: Constants.appName,
            buildAction: .buildAction(targets: [.target(Constants.appName)]),
            testAction: .targets(allTestTargets),
            runAction: .runAction(
                configuration: .debug,
                // Те же флаги, что использует scripts/sim.sh. Включаются галочкой в Edit Scheme.
                arguments: .arguments(launchArguments: [
                    .launchArgument(name: "-SpacelyMock YES", isEnabled: false),
                    .launchArgument(name: "-SpacelyRoute overview", isEnabled: false),
                    .launchArgument(name: "-SpacelyLogActions YES", isEnabled: false),
                ])
            )
        )
    ]
        + Module.allCases.filter(\.hasTests).map { module in
            .scheme(
                name: module.name,
                buildAction: .buildAction(targets: [.target(module.name)]),
                testAction: .targets(["\(module.name)Tests"])
            )
        }
)
