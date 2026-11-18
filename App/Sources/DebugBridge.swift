#if DEBUG
    import AppFeature
    import Foundation

    /// Debug commands from `scripts/sim.sh` sent as Darwin notifications (`xcrun simctl spawn <udid> notifyutil -p
    /// app.spacely.Spacely.debug.<command>`).
    ///
    /// Unlike `simctl openurl`, notifications don't trigger the "Open in Spacely?" system alert, so they work
    /// unattended. Debug builds only.
    enum DebugBridge {
        enum Command: String, CaseIterable {
            /// Prints `AppFeature.State` to stdout.
            case state
        }

        static let prefix = "app.spacely.Spacely.debug."

        static func start() {
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            for command in Command.allCases {
                CFNotificationCenterAddObserver(
                    center, nil,
                    { _, _, name, _, _ in
                        guard let name = name?.rawValue as String? else { return }
                        Task { @MainActor in DebugBridge.handle(name) }
                    },
                    (prefix + command.rawValue) as CFString, nil, .deliverImmediately
                )
            }
        }

        @MainActor
        private static func handle(_ name: String) {
            guard let command = Command(rawValue: String(name.dropFirst(prefix.count))) else { return }
            switch command {
            case .state:
                SpacelyApp.store.send(.deepLink(.dumpState))
            }
        }
    }
#endif
