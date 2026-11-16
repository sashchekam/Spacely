import ComposableArchitecture
import SpacelyCore

/// Шторка настроек сжатия: пресеты, «Дополнительно», «Заменить / Копия», прогноз.
@Reducer
public struct CompressionSetupFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Категория, из которой открыта шторка; `nil` — ручной выбор через `PhotosPicker`.
        public var category: MediaCategory?

        public init(category: MediaCategory? = nil) {
            self.category = category
        }
    }

    public enum Action: Sendable {
        case cancelButtonTapped
        case startButtonTapped
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            case start
        }
    }

    @Dependency(\.dismiss) var dismiss

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .cancelButtonTapped:
                return .run { [dismiss] _ in await dismiss() }
            case .startButtonTapped:
                return .send(.delegate(.start))
            case .delegate:
                return .none
            }
        }
    }
}
