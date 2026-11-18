import AppFeature
import Foundation
import SpacelyCore
import os

/// Development launch arguments, e.g. `xcrun simctl launch booted app.spacely.Spacely -SpacelyRoute browser/videos
/// -SpacelyMock YES`, or set in the Spacely scheme (Edit Scheme → Run → Arguments). See `scripts/sim.sh help`.
struct LaunchOptions {
    /// `-SpacelyRoute <route>`: the screen to open at launch, in deep link format (`browser/videos`).
    var route: AppRoute?
    /// `-SpacelyMock YES`: fake data instead of PhotoKit (`previewValue` of all dependencies).
    var useMocks = false
    /// `-SpacelyAccess limited`: library access in mock mode: `notDetermined` (onboarding), `limited` (banner),
    /// `denied` (placeholder). Full access if omitted.
    var mockAccess: LibraryAccess?
    /// `-SpacelyLogActions YES`: prints every action and state diff to stdout.
    var logActions = false
    /// `-SpacelyDeletionCheck YES`: the batch deletion debug screen instead of the app (`DeletionCheckView`). Debug
    /// only.
    var deletionCheck = false
    /// The process hosts `SpacelyIntegrationTests`: no UI or dependencies are started, so the scanner doesn't run
    /// alongside the tests.
    var isTestHost = false

    static let current: LaunchOptions = {
        let defaults = UserDefaults.standard
        var options = LaunchOptions()
        if let string = defaults.string(forKey: "SpacelyRoute") {
            if case .route(let route) = DeepLink(string: string) {
                options.route = route
            } else {
                Logger.navigation.error("Неизвестный маршрут в -SpacelyRoute: \(string, privacy: .public)")
            }
        }
        #if DEBUG
            options.useMocks = defaults.bool(forKey: "SpacelyMock")
            options.mockAccess = defaults.string(forKey: "SpacelyAccess").flatMap(LibraryAccess.init(rawValue:))
            options.logActions = defaults.bool(forKey: "SpacelyLogActions")
            options.deletionCheck = defaults.bool(forKey: "SpacelyDeletionCheck")
            options.isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #endif
        return options
    }()
}
