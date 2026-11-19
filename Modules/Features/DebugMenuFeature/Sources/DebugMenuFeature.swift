import ComposableArchitecture
import Foundation
import SpacelyCore

/// Developer tools. Debug builds open it by shaking the device (`AppFeature.Action.deviceShaken`) or with the
/// `spacely://debug` link.
@Reducer
public struct DebugMenuFeature {
    @Reducer
    public enum Path {
        case remoteConfig(RemoteConfigListFeature)
        case remoteConfigKey(RemoteConfigKeyFeature)
    }

    /// A screen inside the menu, for routes (`debug/remote-config?key=demo_limit`).
    public enum Screen: Equatable, Sendable {
        case remoteConfig
        /// Over the list of parameters.
        case remoteConfigKey(String)
    }

    @ObservableState
    public struct State: Equatable, Sendable {
        public var build: BuildInfo
        @SharedReader(.remoteConfigSnapshot)
        public var remoteConfig
        public var isRefreshingRemoteConfig = false
        public var path = StackState<Path.State>()

        public init(screen: Screen? = nil) {
            @Dependency(\.buildInfo)
            var buildInfo
            self.build = buildInfo.current()
            switch screen {
            case nil:
                break
            case .remoteConfig:
                path = StackState([.remoteConfig(RemoteConfigListFeature.State())])
            case .remoteConfigKey(let name):
                path = StackState([
                    .remoteConfig(RemoteConfigListFeature.State()),
                    .remoteConfigKey(RemoteConfigKeyFeature.State(name: name)),
                ])
            }
        }
    }

    public enum Action: Sendable {
        case closeButtonTapped
        case path(StackActionOf<Path>)
        case refreshRemoteConfigButtonTapped
        case remoteConfigRefreshed
        case removeAllOverridesButtonTapped
    }

    @Dependency(\.dismiss)
    var dismiss
    @Dependency(\.remoteConfig)
    var remoteConfig

    public init() { }

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .closeButtonTapped:
                return .run { [dismiss] _ in await dismiss() }

            case .refreshRemoteConfigButtonTapped:
                state.isRefreshingRemoteConfig = true
                return .run { [remoteConfig] send in
                    await remoteConfig.refresh(true)
                    await send(.remoteConfigRefreshed)
                }

            case .remoteConfigRefreshed:
                state.isRefreshingRemoteConfig = false
                return .none

            case .removeAllOverridesButtonTapped:
                return .run { [remoteConfig] _ in remoteConfig.removeAllOverrides() }

            case .path:
                return .none
            }
        }
        .forEach(\.path, action: \.path)
    }
}

extension DebugMenuFeature.Path.State: Equatable, Sendable { }
extension DebugMenuFeature.Path.Action: Sendable { }
