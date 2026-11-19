import ComposableArchitecture
import SpacelyCore
import SwiftUI

public struct DebugMenuView: View {
    @Bindable
    var store: StoreOf<DebugMenuFeature>

    public init(store: StoreOf<DebugMenuFeature>) {
        self.store = store
    }

    public var body: some View {
        NavigationStack(path: $store.scope(\.path, action: \.path)) {
            Form {
                buildSection
                remoteConfigSection
                AnalyticsSection(status: store.analytics) {
                    store.send(.sendTestEventButtonTapped)
                }
            }
            // Long press copies a value, e.g. the version for a bug report.
            .textSelection(.enabled)
            .navigationTitle(Text("Отладка", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        store.send(.closeButtonTapped)
                    } label: {
                        Label {
                            Text("Закрыть", bundle: .module)
                        } icon: {
                            Image(systemName: "xmark")
                        }
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("debugMenu.close")
                }
            }
        } destination: { store in
            switch store.case {
            case .remoteConfig(let store):
                RemoteConfigListView(store: store)
            case .remoteConfigKey(let store):
                RemoteConfigKeyView(store: store)
            case .analytics(let store):
                AnalyticsJournalView(store: store)
            }
        }
    }

    private var build: BuildInfo { store.build }

    private var buildSection: some View {
        Section {
            row("version", Text("Версия", bundle: .module)) {
                Text(verbatim: "\(build.version) (\(build.build))")
            }
            row("bundleID", Text("Идентификатор", bundle: .module)) {
                Text(verbatim: build.bundleID)
            }
        } header: {
            Text("Сборка", bundle: .module)
        }
    }

    private var remoteConfig: RemoteConfigSnapshot { store.remoteConfig }

    private var remoteConfigSection: some View {
        Section {
            row("remoteConfig.origin", Text("Значения", bundle: .module)) {
                switch remoteConfig.origin {
                case .defaults:
                    Text("По умолчанию", bundle: .module)
                case .cache(let date):
                    Text("Кэш от \(date, format: .dateTime.day().month().hour().minute())", bundle: .module)
                case .server(let date):
                    Text("Firebase, \(date, format: .dateTime.day().month().hour().minute())", bundle: .module)
                }
            }
            if !remoteConfig.canFetch {
                Text("Firebase не подключён: в приложении нет GoogleService-Info.plist", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let error = remoteConfig.fetchError {
                Text("Не загрузилось: \(error)", bundle: .module)
                    .font(.footnote)
                    // Firebase puts the server's whole answer into the description.
                    .lineLimit(6)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("debugMenu.remoteConfig.error")
            }
            NavigationLink(state: DebugMenuFeature.Path.State.remoteConfig(RemoteConfigListFeature.State())) {
                LabeledContent {
                    if remoteConfig.overrides.isEmpty {
                        Text(RemoteConfigKeys.all.count, format: .number)
                    } else {
                        Text("Переопределено: \(remoteConfig.overrides.count)", bundle: .module)
                    }
                } label: {
                    Text("Параметры", bundle: .module)
                }
            }
            .accessibilityIdentifier("debugMenu.remoteConfig.keys")
            Button {
                store.send(.refreshRemoteConfigButtonTapped)
            } label: {
                // Not `LabeledContent`: its label keeps the primary color in a disabled button.
                HStack {
                    Text("Загрузить заново", bundle: .module)
                    Spacer()
                    if store.isRefreshingRemoteConfig {
                        ProgressView()
                    }
                }
            }
            .disabled(!remoteConfig.canFetch || store.isRefreshingRemoteConfig)
            .accessibilityIdentifier("debugMenu.remoteConfig.refresh")
            Button(role: .destructive) {
                store.send(.removeAllOverridesButtonTapped)
            } label: {
                Text("Сбросить переопределения", bundle: .module)
            }
            .disabled(remoteConfig.overrides.isEmpty)
            .accessibilityIdentifier("debugMenu.remoteConfig.reset")
        } header: {
            Text(verbatim: "Remote Config")
        }
    }

    private func row(_ id: String, _ title: Text, @ViewBuilder value: () -> some View) -> some View {
        LabeledContent {
            value()
        } label: {
            title
        }
        .accessibilityIdentifier("debugMenu.\(id)")
    }
}

#Preview {
    DebugMenuView(
        store: Store(initialState: DebugMenuFeature.State()) {
            DebugMenuFeature()
        } withDependencies: {
            $0.context = .preview
        })
}
