import ProjectDescription
import ProjectDescriptionHelpers

/// Home Screen quick actions. The type is an `AppRoute` link opened by `QuickActions` in the app. The system shows at
/// most four. Titles are translated in `App/Resources/InfoPlist.xcstrings`, where the Russian title is the key.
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

/// Shared by the app and the widget extension: the version (an embedded extension must match) and the App Group where
/// the app puts the totals snapshot (`WidgetSnapshotStore`).
let sharedSettings: SettingsDictionary = [
    "MARKETING_VERSION": "0.1.0",
    "CURRENT_PROJECT_VERSION": "1",
    "SPACELY_APP_GROUP": .string(Constants.appGroup),
]

/// A file in the repository rather than `.dictionary`: Tuist rewrites a generated one on every `tuist generate`, and a
/// build running at that moment fails ("Entitlements file … was modified during the build"). The group identifier comes
/// from `SPACELY_APP_GROUP`.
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
        // The Tuist template sets armv7, with which iOS 26 refuses to launch the app.
        "UIRequiredDeviceCapabilities": ["arm64"],
        // The launch screen matches the splash's first frame (`LaunchSplash`).
        "UILaunchScreen": [
            "UIColorName": "LaunchBackground",
            "UIImageName": "LaunchMark",
        ],
        // The prompts are shown from `App/Resources/InfoPlist.xcstrings` in every language, Russian included: edit the
        // text there.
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
        // Firebase Analytics (`FirebaseAnalyticsSink`). Nothing is collected until the app applies the user's choice
        // from settings; SwiftUI screens would be reported as `UIHostingController`, so they're logged by hand; no
        // IDFV, no ads.
        "FIREBASE_ANALYTICS_COLLECTION_ENABLED": false,
        "FirebaseAutomaticScreenReportingEnabled": false,
        "GOOGLE_ANALYTICS_IDFV_COLLECTION_ENABLED": false,
        "GOOGLE_ANALYTICS_REGISTRATION_WITH_AD_NETWORK_ENABLED": false,
        "GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_STORAGE": false,
        "GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_USER_DATA": false,
        "GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_PERSONALIZATION_SIGNALS": false,
    ]),
    sources: ["App/Sources/**"],
    // App/Shared holds the brand colors shared with the widgets.
    resources: ["App/Resources/**", "App/Shared/**"],
    entitlements: appGroupEntitlements,
    scripts: [
        // Runs on every build: the commit and the uncommitted changes can change without any input file changing.
        .post(
            script: #""$SRCROOT/scripts/build-stamp.sh""#,
            name: "Build stamp",
            outputPaths: ["$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/BuildStamp.plist"],
            basedOnDependencyAnalysis: false
        )
    ],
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
            // The build stamp runs git, which reads the whole `.git` directory: the sandbox allows only declared
            // input files.
            "ENABLE_USER_SCRIPT_SANDBOXING": "NO",
            // Firebase registers its components in `+load`; without `-ObjC` the linker drops them from the static
            // libraries, `RemoteConfig.remoteConfig()` returns nil and Analytics stays unregistered.
            "OTHER_LDFLAGS": "$(inherited) -ObjC",
        ]) { _, new in new })
)

/// Home Screen widgets (WidgetKit). They don't scan the library but read the totals snapshot the app puts into the App
/// Group. TCA isn't linked here, only domain types, the snapshot and DesignSystem components.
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

let uiTestsTarget: Target = .target(
    name: "\(Constants.appName)UITests",
    destinations: Constants.destinations,
    product: .uiTests,
    bundleId: "\(Constants.bundleId).uitests",
    deploymentTargets: Constants.deploymentTargets,
    infoPlist: .default,
    sources: ["App/UITests/**/*.swift"],
    resources: ["App/UITests/Scenarios/*.json"],
    dependencies: [.target(name: Constants.appName)]
)

/// Integration tests on the real library (scripts/sim.sh integration). They run inside the app process (TEST_HOST) to
/// use its photo access: `simctl privacy grant` has no effect on PhotoKit.
let integrationTestsTarget: Target = .target(
    name: "\(Constants.appName)IntegrationTests",
    destinations: Constants.destinations,
    product: .unitTests,
    bundleId: "\(Constants.bundleId).integrationtests",
    deploymentTargets: Constants.deploymentTargets,
    infoPlist: .default,
    sources: ["App/IntegrationTests/**"],
    // The modules are already linked into the app: Tuist links only TestSupport into the test bundle, the rest comes
    // from the app process (BUNDLE_LOADER).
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

/// Unit and integration tests compare Russian strings, so they run in Russian whatever the simulator language is.
let russianTests: TestActionOptions = .options(
    language: .init(identifier: Constants.testLanguage), region: Constants.testRegion)

let allTestTargets: [TestableTarget] =
    Module.allCases.filter(\.hasTests).map { "\($0.name)Tests" } + ["\(Constants.appName)IntegrationTests"]

let uiTestsSchemeName = "\(Constants.appName)UITests"

let project = Project(
    name: Constants.appName,
    options: .options(
        automaticSchemesOptions: .disabled,
        defaultKnownRegions: Constants.localizations + ["Base"],
        developmentRegion: Constants.developmentRegion,
        disableSynthesizedResourceAccessors: true
    ),
    settings: .project,
    targets: [appTarget, widgetsTarget, uiTestsTarget, integrationTestsTarget] + Module.allCases.flatMap(\.targets),
    schemes: [
        .scheme(
            name: Constants.appName,
            buildAction: .buildAction(targets: [.target(Constants.appName)]),
            testAction: .targets(allTestTargets, options: russianTests),
            runAction: .runAction(
                configuration: .debug,
                // The same flags scripts/sim.sh uses; enable them in Edit Scheme.
                arguments: .arguments(launchArguments: [
                    .launchArgument(name: "-SpacelyMock YES", isEnabled: false),
                    .launchArgument(name: "-SpacelyRoute overview", isEnabled: false),
                    .launchArgument(name: "-SpacelyLogActions YES", isEnabled: false),
                ])
            )
        ),
        // A separate scheme without a test language: Xcode passes it to the app too, and it would override the language
        // chosen in the app (`LanguageUITests`). The other UI tests launch the app in Russian themselves.
        .scheme(
            name: uiTestsSchemeName,
            buildAction: .buildAction(targets: [.target(Constants.appName)]),
            testAction: .targets([.testableTarget(target: .target(uiTestsTarget.name))])
        ),
    ]
        + Module.allCases.filter(\.hasTests).map { module in
            .scheme(
                name: module.name,
                buildAction: .buildAction(targets: [.target(module.name)]),
                testAction: .targets(["\(module.name)Tests"], options: russianTests)
            )
        }
)
