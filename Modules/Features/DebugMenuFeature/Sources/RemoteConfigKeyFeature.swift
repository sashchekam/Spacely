import ComposableArchitecture
import Foundation
import SpacelyCore

/// One parameter: its value from every source and a local override, which applies at once.
@Reducer
public struct RemoteConfigKeyFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public let name: String
        @SharedReader(.remoteConfigSnapshot)
        var snapshot
        /// The override being typed; a `bool` is picked instead.
        var draft = ""
        var draftError: RemoteConfigValueError?

        public init(name: String) {
            self.name = name
            if let descriptor {
                draft = Self.editable(snapshot.resolved(descriptor).text, kind: descriptor.kind)
            }
        }

        /// `nil` for a name that isn't in `RemoteConfigKeys` (a stale link).
        var descriptor: RemoteConfigKeyDescriptor? { RemoteConfigKeys.descriptor(named: name) }

        var override: String? { snapshot.overrides[name] }

        /// JSON is edited pretty-printed; it's saved compact.
        static func editable(_ text: String, kind: RemoteConfigValueKind) -> String {
            guard kind == .json,
                let object = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed),
                let data = try? JSONSerialization.data(
                    withJSONObject: object,
                    options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]),
                let pretty = String(data: data, encoding: .utf8)
            else { return text }
            return pretty
        }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        case applyButtonTapped
        /// `nil`: no override.
        case boolOverrideSelected(Bool?)
        case removeOverrideButtonTapped
    }

    @Dependency(\.remoteConfig)
    var remoteConfig

    public init() { }

    public var body: some ReducerOf<Self> {
        BindingReducer()
            .onChange(of: \.draft) { _, state in
                state.draftError = nil
                return .none
            }
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .applyButtonTapped:
                guard let descriptor = state.descriptor else { return .none }
                switch descriptor.normalize(state.draft) {
                case .success(let text):
                    return setOverride(text, for: state.name)
                case .failure(let error):
                    state.draftError = error
                    return .none
                }

            case .boolOverrideSelected(let value):
                return setOverride(value?.remoteConfigString, for: state.name)

            case .removeOverrideButtonTapped:
                // The shared snapshot catches up a moment later, so the draft is computed without the override here.
                if let descriptor = state.descriptor {
                    var snapshot = state.snapshot
                    snapshot.overrides[state.name] = nil
                    state.draft = State.editable(snapshot.resolved(descriptor).text, kind: descriptor.kind)
                    state.draftError = nil
                }
                return setOverride(nil, for: state.name)
            }
        }
    }

    private func setOverride(_ text: String?, for name: String) -> Effect<Action> {
        .run { [remoteConfig] _ in remoteConfig.setOverride(name, text) }
    }
}
