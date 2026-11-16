import Foundation

/// Запись истории: файл, сжатый приложением. По `resultAssetID` сканер узнаёт уже сжатые файлы,
/// по записям с удалённым оригиналом считается «Сэкономлено за всё время».
public struct CompressionRecord: Hashable, Codable, Sendable {
    public var originalAssetID: String
    public var resultAssetID: String
    public var kind: MediaKind
    public var originalSize: Int64
    public var resultSize: Int64
    public var compressedAt: Date
    /// Оригинал удалён — место действительно освободилось (после «Недавно удалённых»).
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

/// Статистика «Сэкономлено за всё время»: только файлы, оригиналы которых удалены.
public struct CompressionStatistics: Hashable, Codable, Sendable {
    public var fileCount: Int
    public var savedBytes: Int64

    public init(fileCount: Int = 0, savedBytes: Int64 = 0) {
        self.fileCount = fileCount
        self.savedBytes = savedBytes
    }
}
