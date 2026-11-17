import AppFeature
import ComposableArchitecture
import SwiftUI

@main
struct SpacelyApp: App {
    /// Быстрые действия на иконке (`QuickActions`).
    @UIApplicationDelegateAdaptor
    private var appDelegate: AppDelegate

    @MainActor
    static let store: StoreOf<AppFeature> = {
        #if DEBUG
            // stdout перенаправляется в файл (scripts/sim.sh) — без этого вывод копится в буфере.
            setvbuf(stdout, nil, _IOLBF, 0)
        #endif
        let options = LaunchOptions.current
        AppDependencies.prepare(options)
        // Маршрут открывает экран сразу, обычный запуск — со сплэша.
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
