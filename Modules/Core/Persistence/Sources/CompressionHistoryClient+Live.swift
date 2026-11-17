import SpacelyCore

extension CompressionHistoryClient {
    /// Клиент поверх истории, в которую пишет очередь сжатия (один экземпляр на процесс).
    public static func live(history: HistoryStore) -> Self {
        Self(statistics: { try await history.statistics() })
    }
}
