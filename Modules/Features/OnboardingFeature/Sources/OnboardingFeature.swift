import ComposableArchitecture
import SpacelyCore

/// Онбординг: 2–3 экрана и запрос доступа к галерее.
@Reducer
public struct OnboardingFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public init() {}
    }

    public enum Action: Sendable {
        case continueButtonTapped
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            case finished
        }
    }

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .continueButtonTapped:
                return .send(.delegate(.finished))
            case .delegate:
                return .none
            }
        }
    }
}
