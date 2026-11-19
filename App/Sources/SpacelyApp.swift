import AppFeature
import ComposableArchitecture
import SwiftUI

@main
struct SpacelyApp: App {
    @UIApplicationDelegateAdaptor
    private var appDelegate: AppDelegate

    @MainActor
    static let store: StoreOf<AppFeature> = {
        #if DEBUG
            // stdout is redirected to a file by scripts/sim.sh; without line buffering the output stays in the buffer.
            setvbuf(stdout, nil, _IOLBF, 0)
        #endif
        let options = LaunchOptions.current
        AppDependencies.prepare(options)
        // A route opens its screen immediately; a regular launch starts with the splash.
        let initialState = options.route.map(AppFeature.State.init(route:)) ?? AppFeature.State(splash: .waiting)
        return Store(initialState: initialState) {
            if options.logActions {
                AppFeature()._printChanges()
            } else {
                AppFeature()
            }
        }
    }()

    init() {
        #if DEBUG
            DebugBridge.start()
        #endif
        AppDependencies.configureFirebase(LaunchOptions.current)
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
                let options = LaunchOptions.current
                if options.isTestHost {
                    Color.clear
                } else if options.deletionCheck {
                    DeletionCheckView()
                } else {
                    AppView(store: Self.store)
                }
            #else
                AppView(store: Self.store)
            #endif
        }
    }
}
