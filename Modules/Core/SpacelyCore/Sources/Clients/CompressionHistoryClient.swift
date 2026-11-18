import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
public struct CompressionHistoryClient: Sendable {
    /// Only files whose originals were deleted, i.e. space was actually freed.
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
