import AppFeature
import ComposableArchitecture
import SwiftUI

@main
struct SpacelyApp: App {
    @MainActor static let store: StoreOf<AppFeature> = {
        #if DEBUG
            // stdout перенаправляется в файл (scripts/sim.sh) — без этого вывод копится в буфере.
            setvbuf(stdout, nil, _IOLBF, 0)
        #endif
        let options = LaunchOptions.current
        AppDependencies.prepare(options)
        let initialState = options.route.map(AppFeature.State.init(route:)) ?? AppFeature.State()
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
    }

    var body: some Scene {
        WindowGroup {
            AppView(store: Self.store)
        }
    }
}
