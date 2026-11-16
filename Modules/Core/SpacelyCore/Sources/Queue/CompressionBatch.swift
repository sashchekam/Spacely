import Foundation

/// Пачка файлов, запущенная на сжатие с одними настройками. Хранится в SwiftData, переживает выгрузку из памяти.
public struct CompressionBatch: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var settings: CompressionSettings
    public var saveMode: SaveMode
    /// Задачи в порядке обработки.
    public var jobs: [CompressionJob]

    public init(
        id: UUID,
        createdAt: Date,
        settings: CompressionSettings,
        saveMode: SaveMode,
        jobs: [CompressionJob]
    ) {
        self.id = id
        self.createdAt = createdAt
        self.settings = settings
        self.saveMode = saveMode
        self.jobs = jobs
    }

    /// Сколько файлов обработано (успешно, «Уже оптимален», с ошибкой или отменено).
    public var finishedCount: Int { jobs.filter(\.status.isFinished).count }

    /// Все задачи обработаны — баннер «Сжатие прервано» не нужен.
    public var isFinished: Bool { jobs.allSatisfy(\.status.isFinished) }
}

/// Задача очереди: один файл.
public struct CompressionJob: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    /// `localIdentifier` оригинала.
    public var assetID: String
    public var kind: MediaKind
    public var status: Status
    public var originalSize: Int64
    /// Размер результата, байт (после успешного сжатия).
    public var resultSize: Int64?
    /// `localIdentifier` созданного ассета.
    public var resultAssetID: String?
    /// Причина ошибки для списка неудач.
    public var failureMessage: String?

    public init(
        id: UUID,
        assetID: String,
        kind: MediaKind,
        status: Status = .pending,
        originalSize: Int64,
        resultSize: Int64? = nil,
        resultAssetID: String? = nil,
        failureMessage: String? = nil
    ) {
        self.id = id
        self.assetID = assetID
        self.kind = kind
        self.status = status
        self.originalSize = originalSize
        self.resultSize = resultSize
        self.resultAssetID = resultAssetID
        self.failureMessage = failureMessage
    }

    /// `rawValue` хранится в SwiftData — не меняй его у существующих значений.
    public enum Status: String, CaseIterable, Codable, Hashable, Sendable {
        case pending
        /// Сжимается; после прерывания начинается заново.
        case running
        case completed
        /// Результат не меньше 90% оригинала и отброшен.
        case alreadyOptimal = "already-optimal"
        case failed
        case cancelled

        public var isFinished: Bool {
            switch self {
            case .pending, .running: false
            case .completed, .alreadyOptimal, .failed, .cancelled: true
            }
        }
    }
}
