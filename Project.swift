import ProjectDescription
import ProjectDescriptionHelpers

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
        "UILaunchScreen": [:],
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
    ]),
    sources: ["App/Sources/**"],
    resources: ["App/Resources/**"],
    dependencies: Module.allCases
        .filter { $0.layer != .testing }
        .map { .target(name: $0.name) }
        + [.external(name: External.composableArchitecture.rawValue)],
    settings: .settings(base: [
        "MARKETING_VERSION": "0.1.0",
        "CURRENT_PROJECT_VERSION": "1",
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "SWIFT_DEFAULT_ACTOR_ISOLATION": "MainActor",
        "TARGETED_DEVICE_FAMILY": "1,2",
    ])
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

let allTestTargets: [TestableTarget] =
    Module.allCases.filter(\.hasTests).map { "\($0.name)Tests" } + ["\(Constants.appName)UITests"]

let project = Project(
    name: Constants.appName,
    options: .options(
        automaticSchemesOptions: .disabled,
        defaultKnownRegions: [Constants.developmentRegion, "Base"],
        developmentRegion: Constants.developmentRegion,
        disableSynthesizedResourceAccessors: true
    ),
    settings: .project,
    targets: [appTarget, uiTestsTarget] + Module.allCases.flatMap(\.targets),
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
