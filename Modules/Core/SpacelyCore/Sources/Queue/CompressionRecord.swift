import Foundation

/// A file compressed by the app. The scanner recognizes compressed files by `resultAssetID`; records with deleted
/// originals make up the all-time savings.
public struct CompressionRecord: Hashable, Codable, Sendable {
    public var originalAssetID: String
    public var resultAssetID: String
    public var kind: MediaKind
    public var originalSize: Int64
    public var resultSize: Int64
    public var compressedAt: Date
    /// The space was actually freed (after Recently Deleted).
    public var isOriginalDeleted: Bool

    public init(
        originalAssetID: String,
        resultAssetID: String,
        kind: MediaKind,
        originalSize: Int64,
        resultSize: Int64,
        compressedAt: Date,
        isOriginalDeleted: Bool = false
    ) {
        self.originalAssetID = originalAssetID
        self.resultAssetID = resultAssetID
        self.kind = kind
        self.originalSize = originalSize
        self.resultSize = resultSize
        self.compressedAt = compressedAt
        self.isOriginalDeleted = isOriginalDeleted
    }

    public var savedBytes: Int64 { max(0, originalSize - resultSize) }
}

/// Only files whose originals were deleted.
public struct CompressionStatistics: Hashable, Codable, Sendable {
    public var fileCount: Int
    public var savedBytes: Int64

    public init(fileCount: Int = 0, savedBytes: Int64 = 0) {
        self.fileCount = fileCount
        self.savedBytes = savedBytes
    }
}
