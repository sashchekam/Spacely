import ComposableArchitecture
import SpacelyCore

/// Сетка медиа категории: бейджи экономии, сортировка, фильтры, выбор.
@Reducer
public struct MediaBrowserFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public var category: MediaCategory

        public init(category: MediaCategory) {
            self.category = category
        }
    }

    public enum Action: Sendable {
        case compressButtonTapped
        case itemTapped(id: String)
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            case compress(MediaCategory)
            case compare(itemID: String)
        }
    }

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .compressButtonTapped:
                return .send(.delegate(.compress(state.category)))
            case .itemTapped(let id):
                return .send(.delegate(.compare(itemID: id)))
            case .delegate:
                return .none
            }
        }
    }
}
