import ComposableArchitecture
import SpacelyCore

/// Настройки: значения по умолчанию, геолокация, исключения, статистика.
@Reducer
public struct SettingsFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public init() {}
    }

    public enum Action: Sendable {}

    public init() {}

    public var body: some ReducerOf<Self> {
        EmptyReducer()
    }
}
