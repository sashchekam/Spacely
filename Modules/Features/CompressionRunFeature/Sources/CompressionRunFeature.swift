import ComposableArchitecture
import SpacelyCore

/// Прогресс и результат сжатия, удаление оригиналов, инструкция про «Недавно удалённые».
@Reducer
public struct CompressionRunFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public init() {}
    }

    public enum Action: Sendable {
        case doneButtonTapped
    }

    @Dependency(\.dismiss) var dismiss

    public init() {}

    public var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .doneButtonTapped:
                return .run { [dismiss] _ in await dismiss() }
            }
        }
    }
}
