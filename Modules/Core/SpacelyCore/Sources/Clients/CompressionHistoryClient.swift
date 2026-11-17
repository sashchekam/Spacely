import Dependencies
import DependenciesMacros
import Foundation

/// История сжатий для настроек: «Сэкономлено за всё время».
/// Живая реализация — `CompressionHistoryClient.live(history:)` в модуле `Persistence`.
@DependencyClient
public struct CompressionHistoryClient: Sendable {
    /// Только файлы, оригиналы которых удалены, — место действительно освободилось.
    public var statistics: @Sendable () async throws -> CompressionStatistics
}

extension CompressionHistoryClient: TestDependencyKey {
    public static let testValue = CompressionHistoryClient()

    public static let previewValue = CompressionHistoryClient(
        statistics: { CompressionStatistics(fileCount: 418, savedBytes: 23_600_000_000) }
    )
}

extension DependencyValues {
    public var compressionHistory: CompressionHistoryClient {
        get { self[CompressionHistoryClient.self] }
        set { self[CompressionHistoryClient.self] = newValue }
    }
}
