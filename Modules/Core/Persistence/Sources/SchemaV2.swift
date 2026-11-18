import Foundation
import SpacelyCore
import SwiftData

/// Store schema, version 2: the scanner cache stores the Live Photo paired video size (`pairedVideoSize`).
///
/// The other models are unchanged but redeclared: each schema version has its own model classes.
enum SchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [CachedAsset.self, QueuedBatch.self, QueuedJob.self, HistoryEntry.self]
    }

    @Model final class CachedAsset {
        @Attribute(.unique)
        var assetID: String
        var kindRaw: String
        var photoFormatRaw: String?
        var pixelWidth: Int
        var pixelHeight: Int
        var duration: Double
        /// Including the Live Photo paired video.
        var fileSize: Int64
        /// New in V2.
        var pairedVideoSize: Int64 = 0
        var isFileSizeEstimated: Bool
        var creationDate: Date?
        var traitsRaw: Int
        var updatedAt: Date

        init(assetID: String) {
            self.assetID = assetID
            kindRaw = MediaKind.photo.rawValue
            pixelWidth = 0
            pixelHeight = 0
            duration = 0
            fileSize = 0
            pairedVideoSize = 0
            isFileSizeEstimated = false
            traitsRaw = 0
            updatedAt = .now
        }
    }

    @Model final class QueuedBatch {
        @Attribute(.unique)
        var batchID: UUID
        var createdAt: Date
        var settingsData: Data
        var saveModeRaw: String

        init(batchID: UUID, createdAt: Date, settingsData: Data, saveModeRaw: String) {
            self.batchID = batchID
            self.createdAt = createdAt
            self.settingsData = settingsData
            self.saveModeRaw = saveModeRaw
        }
    }

    /// Linked to its batch via `batchID`.
    @Model final class QueuedJob {
        @Attribute(.unique)
        var jobID: UUID
        var batchID: UUID
        var order: Int
        var assetID: String
        var kindRaw: String
        var statusRaw: String
        var originalSize: Int64
        var resultSize: Int64?
        var resultAssetID: String?
        var failureMessage: String?

        init(jobID: UUID, batchID: UUID, order: Int) {
            self.jobID = jobID
            self.batchID = batchID
            self.order = order
            assetID = ""
            kindRaw = MediaKind.photo.rawValue
            statusRaw = CompressionJob.Status.pending.rawValue
            originalSize = 0
        }
    }

    @Model final class HistoryEntry {
        @Attribute(.unique)
        var resultAssetID: String
        var originalAssetID: String
        var kindRaw: String
        var originalSize: Int64
        var resultSize: Int64
        var compressedAt: Date
        var isOriginalDeleted: Bool

        init(resultAssetID: String) {
            self.resultAssetID = resultAssetID
            originalAssetID = ""
            kindRaw = MediaKind.photo.rawValue
            originalSize = 0
            resultSize = 0
            compressedAt = .now
            isOriginalDeleted = false
        }
    }
}
