import ComposableArchitecture
import SpacelyCore

/// Сравнение до/после: ползунок, зум до 100%.
@Reducer
public struct ComparisonFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// `PHAsset.localIdentifier` сравниваемого файла.
        public var itemID: String

        public init(itemID: String) {
            self.itemID = itemID
        }
    }

    public enum Action: Sendable {}

    public init() {}

    public var body: some ReducerOf<Self> {
        EmptyReducer()
    }
}
