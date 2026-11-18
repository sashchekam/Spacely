import Foundation

/// Files compressed with the same settings. Persisted in SwiftData, survives termination.
public struct CompressionBatch: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var settings: CompressionSettings
    public var saveMode: SaveMode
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

    /// Compressed, already optimal, failed or cancelled.
    public var finishedCount: Int { jobs.filter(\.status.isFinished).count }

    public var isFinished: Bool { jobs.allSatisfy(\.status.isFinished) }
}

public struct CompressionJob: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var assetID: String
    public var kind: MediaKind
    public var status: Status
    public var originalSize: Int64
    /// Bytes.
    public var resultSize: Int64?
    public var resultAssetID: String?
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

    /// `rawValue` is stored in SwiftData; don't change existing values.
    public enum Status: String, CaseIterable, Codable, Hashable, Sendable {
        case pending
        /// Restarts after an interruption.
        case running
        case completed
        /// The result wasn't smaller than 90% of the original and was discarded.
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
