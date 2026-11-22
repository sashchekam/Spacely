import AppFeature
import Foundation
import SpacelyCore
import os

/// Development launch arguments, e.g. `xcrun simctl launch booted app.spacely.Spacely -SpacelyRoute browser/videos
/// -SpacelyMock YES`, or set in the Spacely scheme (Edit Scheme → Run → Arguments). See `scripts/sim.sh help`.
struct LaunchOptions {
    #if DEBUG
        enum MockScenario: String {
            case emptyLibrary = "empty-library"
            case scanning
            case interruptedQueue = "interrupted-queue"
        }

        var mockScenario: MockScenario?
    #endif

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
    /// `-SpacelyRemoteConfig '{"demo_limit": 3}'`: remote config overrides for this launch, not saved. Debug only.
    var remoteConfigOverrides: [String: String] = [:]
    /// `-SpacelyAnalytics YES`: a Debug build sends analytics to Firebase (if the user agreed in settings); without it
    /// events only reach the debug menu journal and the log. Add `-FIRDebugEnabled` to see them in DebugView.
    var sendsAnalytics = false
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
                Logger.navigation.error("Unknown route in -SpacelyRoute: \(string, privacy: .public)")
            }
        }
        #if DEBUG
            if let name = defaults.string(forKey: "SpacelyScenario") {
                options.mockScenario = MockScenario(rawValue: name)
                if options.mockScenario == nil {
                    Logger.navigation.error("Unknown mock scenario: \(name, privacy: .public)")
                }
            }
            options.useMocks = defaults.bool(forKey: "SpacelyMock") || options.mockScenario != nil
            options.mockAccess = defaults.string(forKey: "SpacelyAccess").flatMap(LibraryAccess.init(rawValue:))
            options.logActions = defaults.bool(forKey: "SpacelyLogActions")
            options.deletionCheck = defaults.bool(forKey: "SpacelyDeletionCheck")
            options.remoteConfigOverrides = remoteConfigOverrides(in: ProcessInfo.processInfo.arguments)
            options.sendsAnalytics = defaults.bool(forKey: "SpacelyAnalytics")
            options.isTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #endif
        return options
    }()

    /// Read from the arguments, not `UserDefaults`: the argument domain parses a value that looks like a property list,
    /// and JSON could come back as a dictionary or not at all.
    private static func remoteConfigOverrides(in arguments: [String]) -> [String: String] {
        guard let index = arguments.firstIndex(of: "-SpacelyRemoteConfig"), arguments.indices.contains(index + 1) else {
            return [:]
        }
        let json = arguments[index + 1]
        guard let texts = RemoteConfigSnapshot.texts(fromJSON: json) else {
            Logger.remoteConfig.error("-SpacelyRemoteConfig isn't a JSON object: \(json, privacy: .public)")
            return [:]
        }
        return texts
    }
}
