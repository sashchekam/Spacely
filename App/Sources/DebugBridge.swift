#if DEBUG
    import AppFeature
    import Foundation

    /// Команды отладки из `scripts/sim.sh` через Darwin-уведомления
    /// (`xcrun simctl spawn <udid> notifyutil -p app.spacely.Spacely.debug.<команда>`).
    ///
    /// В отличие от `simctl openurl`, уведомления не вызывают системный диалог «Открыть в Spacely?»,
    /// поэтому работают без участия человека. Только Debug-сборки.
    enum DebugBridge {
        enum Command: String, CaseIterable {
            /// Напечатать `AppFeature.State` в stdout.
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
