import ComposableArchitecture
import SpacelyCore

@Reducer
public struct OnboardingFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public var page: Page
        public var isRequestingAccess = false

        public init(page: Page = .intro) {
            self.page = page
        }
    }

    public enum Page: Int, CaseIterable, Hashable, Sendable {
        case intro
        case privacy
        case access
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        case nextButtonTapped
        case continueButtonTapped
        case authorizationResponse(LibraryAccess)
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            /// The overview handles limited access and denial (banner and the "Open Settings" placeholder).
            case finished(LibraryAccess)
        }
    }

    @Dependency(\.photoLibrary)
    var photoLibrary

    @Dependency(\.analytics)
    var analytics

    public init() { }

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none
            case .nextButtonTapped:
                guard let next = Page(rawValue: state.page.rawValue + 1) else {
                    return .send(.continueButtonTapped)
                }
                state.page = next
                return .none
            case .continueButtonTapped:
                guard !state.isRequestingAccess else { return .none }
                state.isRequestingAccess = true
                return .run { [photoLibrary] send in
                    await send(.authorizationResponse(photoLibrary.requestAuthorization()))
                }
            case .authorizationResponse(let access):
                state.isRequestingAccess = false
                return .run { [analytics] send in
                    analytics.log(.libraryAccessResolved(access))
                    analytics.log(.tutorialComplete)
                    await send(.delegate(.finished(access)))
                }
            case .delegate:
                return .none
            }
        }
    }
}
