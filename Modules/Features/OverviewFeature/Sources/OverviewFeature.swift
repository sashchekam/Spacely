import ComposableArchitecture
import SpacelyCore

/// Обзор: хранилище, «Можно освободить ≈ X», карточки категорий, ручной выбор.
///
/// На iPhone — корневой экран, на iPad — боковая панель.
@Reducer
public struct OverviewFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Что открыто справа (подсветка в боковой панели на iPad). Задаёт `AppFeature`.
        public var selection: Selection?

        public init(selection: Selection? = nil) {
            self.selection = selection
        }
    }

    public enum Selection: Hashable, Sendable {
        case category(MediaCategory)
        case settings
    }

    public enum Action: Sendable {
        case categoryTapped(MediaCategory)
        case pickManuallyButtonTapped
        case settingsButtonTapped
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            case openCategory(MediaCategory)
            case pickManually
            case openSettings
        }
    }

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .categoryTapped(let category):
                return .send(.delegate(.openCategory(category)))
            case .pickManuallyButtonTapped:
                return .send(.delegate(.pickManually))
            case .settingsButtonTapped:
                return .send(.delegate(.openSettings))
            case .delegate:
                return .none
            }
        }
    }
}
