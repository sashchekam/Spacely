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
        case authorizationResponse(LibraryAccess)
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            /// Пользователь ответил на запрос доступа; что показать дальше, решает `AppFeature`
            /// (экраны для ограниченного доступа и отказа — этап 6).
            case finished(LibraryAccess)
        }
    }

    @Dependency(\.photoLibrary) var photoLibrary

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .continueButtonTapped:
                return .run { [photoLibrary] send in
                    await send(.authorizationResponse(photoLibrary.requestAuthorization()))
                }
            case .authorizationResponse(let access):
                return .send(.delegate(.finished(access)))
            case .delegate:
                return .none
            }
        }
    }
}
