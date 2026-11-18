import SpacelyCore

extension CompressionHistoryClient {
    public static func live(history: HistoryStore) -> Self {
        Self(statistics: { try await history.statistics() })
    }
}
