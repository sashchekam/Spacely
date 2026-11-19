import ComposableArchitecture
import Foundation
import SpacelyCore

/// Every parameter from `RemoteConfigKeys` with the value the app uses.
@Reducer
public struct RemoteConfigListFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        @SharedReader(.remoteConfigSnapshot)
        var snapshot
        var query = ""

        public init() { }

        var keys: [RemoteConfigKeyDescriptor] {
            let query = query.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { return RemoteConfigKeys.all }
            return RemoteConfigKeys.all.filter { $0.name.localizedStandardContains(query) }
        }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
    }

    public init() { }

    public var body: some ReducerOf<Self> {
        BindingReducer()
    }
}
