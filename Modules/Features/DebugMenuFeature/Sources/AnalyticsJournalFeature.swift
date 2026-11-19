import ComposableArchitecture
import Foundation
import SpacelyCore

/// Recent analytics events, newest first, sent or not.
@Reducer
public struct AnalyticsJournalFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        @SharedReader(.analyticsStatus)
        var status
        var query = ""

        public init() { }

        var entries: [AnalyticsJournalEntry] {
            let query = query.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { return status.journal }
            return status.journal.filter { $0.event.name.localizedStandardContains(query) }
        }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
    }

    public init() { }

    public var body: some ReducerOf<Self> {
        BindingReducer()
    }
}
