import ComposableArchitecture
import Foundation
import SpacelyCore

/// Changes are saved to `@Shared(.userSettings)` right away; the overview and lists recompute totals themselves.
@Reducer
public struct SettingsFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Controls bind to this copy; every change goes to `userSettings`.
        public var settings: UserSettings
        @Shared(.userSettings)
        public var userSettings
        /// `nil` until loaded.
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
