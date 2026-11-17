import ComposableArchitecture
import SpacelyCore

/// Онбординг: что делает приложение, «всё обрабатывается на устройстве», запрос доступа к галерее.
@Reducer
public struct OnboardingFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public var page: Page
        /// Системный запрос доступа на экране.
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
        /// «Продолжить» на первых страницах.
        case nextButtonTapped
        /// «Разрешить доступ к фото».
        case continueButtonTapped
        case authorizationResponse(LibraryAccess)
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            /// Пользователь ответил на запрос доступа. Ограниченный доступ и отказ показывает обзор
            /// (баннер и заглушка с «Открыть Настройки»).
            case finished(LibraryAccess)
        }
    }

    @Dependency(\.photoLibrary)
    var photoLibrary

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
                return .send(.delegate(.finished(access)))
            case .delegate:
                return .none
            }
        }
    }
}
