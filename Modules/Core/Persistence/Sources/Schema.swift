import Foundation
import SpacelyCore
import SwiftData

/// Store schema, version 1. Frozen: stores from the first builds migrate from it (see `SchemaV2`).
///
/// Models are flat, without relationships (SwiftData on iOS 17 is unstable with them); enums are stored as strings and
/// bit masks so predicates work on them. Models are internal: stores expose domain types from `SpacelyCore`. Change
/// models only with a new schema version and a stage in `SpacelyMigrationPlan`.
enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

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
        var fileSize: Int64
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

typealias CachedAsset = SchemaV2.CachedAsset
typealias QueuedBatch = SchemaV2.QueuedBatch
typealias QueuedJob = SchemaV2.QueuedJob
typealias HistoryEntry = SchemaV2.HistoryEntry

typealias CurrentSchema = SchemaV2

enum SpacelyMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] { [migrateV1toV2] }

    /// V1 → V2: the scanner cache gets the Live Photo paired video size (0 by default).
    ///
    /// Lightweight migration: the scanner overwrites old cache records itself, since its cache format version changed
    /// (`ChangeTokenStorage.cacheFormatVersion`) and it rescans the library. Deleting records in a custom stage's
    /// `didMigrate` doesn't work on iOS 17 (checked on the 17.0 simulator).
    static var migrateV1toV2: MigrationStage {
        .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
    }
}

extension ModelContainer {
    /// The app's store. Created once in `App` and passed to the stores (`ScanCacheStore` etc.).
    ///
    /// At most one container per process: on iOS 17 a new `@Model` object binds to the schema of the most recently
    /// created container, and saving into an earlier one fails with error 134020 ("model configuration … is
    /// incompatible"). Tests share one container (`TestContainer`).
    ///
    /// - Parameter inMemory: for tests, nothing is written to disk.
    public static func spacely(inMemory: Bool = false) throws -> ModelContainer {
        if !inMemory {
            // Otherwise on first launch SwiftData logs an error about the missing directory and creates it itself.
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        }
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let configuration = ModelConfiguration(
            "Spacely",
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            cloudKitDatabase: .none
        )
        return try ModelContainer(
            for: schema, migrationPlan: SpacelyMigrationPlan.self, configurations: configuration)
    }

    /// For tests on the shared container (`TestContainer` in `TestSupport`).
    public func removeAllRecords() throws {
        let context = ModelContext(self)
        for model in CurrentSchema.models {
            try context.delete(model: model)
        }
        try context.save()
    }
}
