import ComposableArchitecture
import Foundation
import SpacelyCore

/// Настройки: значения по умолчанию, геолокация, исключения, статистика «Сэкономлено за всё время».
///
/// Изменения сразу сохраняются в `@Shared(.userSettings)` — обзор и списки пересчитывают суммы сами.
@Reducer
public struct SettingsFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Редактируемая копия: элементы управления привязаны к ней, каждое изменение уходит в `userSettings`.
        public var settings: UserSettings
        @Shared(.userSettings)
        public var userSettings
        /// `nil` — ещё не загружена.
        public var statistics: CompressionStatistics?

        public init(statistics: CompressionStatistics? = nil) {
            @Shared(.userSettings)
            var userSettings
            self.settings = userSettings
            self.statistics = statistics
        }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        /// Экран появился: загрузить статистику.
        case task
        case statisticsLoaded(CompressionStatistics)
    }

    @Dependency(\.compressionHistory)
    var compressionHistory

    public init() { }

    public var body: some ReducerOf<Self> {
        BindingReducer()
            .onChange(of: \.settings) { _, settings in
                Reduce { state, _ in
                    state.$userSettings.withLock { $0 = settings }
                    return .none
                }
            }
        Reduce { state, action in
            switch action {
            case .binding:
                return .none
            case .task:
                return .run { [compressionHistory] send in
                    if let statistics = try? await compressionHistory.statistics() {
                        await send(.statisticsLoaded(statistics))
                    }
                }
            case .statisticsLoaded(let statistics):
                state.statistics = statistics
                return .none
            }
        }
    }
}
