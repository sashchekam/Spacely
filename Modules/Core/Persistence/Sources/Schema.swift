import Foundation
import SpacelyCore
import SwiftData

/// Схема хранилища, версия 1. Не меняется: по ней мигрируют хранилища первых сборок (см. `SchemaV2`).
///
/// Модели плоские, без связей (SwiftData на iOS 17 нестабилен со связями); перечисления хранятся
/// строками и битовыми масками, чтобы по ним работали предикаты. Модели — внутренние: наружу
/// хранилища отдают доменные типы из `SpacelyCore`. Изменение моделей — только новой версией схемы
/// и этапом в `SpacelyMigrationPlan`.
enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [CachedAsset.self, QueuedBatch.self, QueuedJob.self, HistoryEntry.self]
    }

    /// Кэш сканера: метаданные файла галереи (`MediaItem`).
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

    /// Пачка в очереди сжатия (`CompressionBatch` без задач).
    @Model final class QueuedBatch {
        @Attribute(.unique)
        var batchID: UUID
        var createdAt: Date
        /// `CompressionSettings` в JSON.
        var settingsData: Data
        var saveModeRaw: String

        init(batchID: UUID, createdAt: Date, settingsData: Data, saveModeRaw: String) {
            self.batchID = batchID
            self.createdAt = createdAt
            self.settingsData = settingsData
            self.saveModeRaw = saveModeRaw
        }
    }

    /// Задача очереди (`CompressionJob`); с пачкой связана через `batchID`.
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

    /// История сжатий (`CompressionRecord`).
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

/// Текущая версия схемы.
typealias CurrentSchema = SchemaV2

enum SpacelyMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] { [migrateV1toV2] }

    /// V1 → V2: в кэше сканера появился размер парного видео Live Photo (по умолчанию 0).
    ///
    /// Лёгкая миграция: старые записи кэша перезапишет сканер — у него новая версия формата кэша
    /// (`ChangeTokenStorage.cacheFormatVersion`), и он проходит галерею с нуля. Удаление записей в `didMigrate`
    /// кастомного этапа на iOS 17 не срабатывает (проверено на симуляторе 17.0).
    static var migrateV1toV2: MigrationStage {
        .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
    }
}

extension ModelContainer {
    /// Хранилище приложения. Создаётся один раз в `App` и передаётся в хранилища (`ScanCacheStore` и др.).
    ///
    /// Не больше одного контейнера на процесс: на iOS 17 новый `@Model`-объект привязывается к схеме
    /// последнего созданного контейнера, и сохранение в более ранний падает с ошибкой 134020
    /// («model configuration … is incompatible»). Тесты используют общий контейнер (`TestContainer`).
    ///
    /// - Parameter inMemory: `true` — для тестов: данные не пишутся на диск.
    public static func spacely(inMemory: Bool = false) throws -> ModelContainer {
        if !inMemory {
            // Без этого при первом запуске SwiftData пишет в лог ошибку о недоступной папке и создаёт её сам.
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

    /// Удаляет все записи всех моделей — для тестов на общем контейнере (`TestContainer` в `TestSupport`).
    public func removeAllRecords() throws {
        let context = ModelContext(self)
        for model in CurrentSchema.models {
            try context.delete(model: model)
        }
        try context.save()
    }
}
