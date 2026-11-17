import Foundation
import SpacelyCore
import SwiftData

/// История сжатых файлов: исключение уже сжатых при сканировании и статистика «Сэкономлено за всё время».
public actor HistoryStore: ModelActor {
    public nonisolated let modelContainer: ModelContainer
    public nonisolated let modelExecutor: any ModelExecutor
    private nonisolated let broadcaster = ChangeBroadcaster()

    /// Один экземпляр на процесс: сканер узнаёт о новых записях очереди через `changes()`.
    public init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    }

    /// Сигнал после каждого изменения истории этим экземпляром хранилища.
    ///
    /// Сканер по нему перечитывает `compressedAssetIDs()`: файл, только что созданный очередью,
    /// помечается «Уже сжато» и не попадает в «Можно освободить».
    public nonisolated func changes() -> AsyncStream<Void> {
        broadcaster.stream()
    }

    /// Добавляет запись или обновляет существующую (по `resultAssetID`).
    public func record(_ record: CompressionRecord) throws {
        let resultID = record.resultAssetID
        let existing = try modelContext.fetch(
            FetchDescriptor<HistoryEntry>(predicate: #Predicate { $0.resultAssetID == resultID })
        ).first
        let entry = existing ?? HistoryEntry(resultAssetID: resultID)
        if existing == nil {
            modelContext.insert(entry)
        }
        entry.update(from: record)
        try modelContext.save()
        broadcaster.send()
    }

    /// Записи от новых к старым.
    public func records() throws -> [CompressionRecord] {
        let descriptor = FetchDescriptor<HistoryEntry>(sortBy: [SortDescriptor(\.compressedAt, order: .reverse)])
        return try modelContext.fetch(descriptor).compactMap(\.record)
    }

    /// Записи по оригиналам, сжатым не раньше `date`, — очередь по ним узнаёт файлы, которые успели
    /// сохраниться в галерею перед выгрузкой приложения из памяти.
    public func records(originalAssetIDs ids: [String], since date: Date) throws -> [CompressionRecord] {
        guard !ids.isEmpty else { return [] }
        let descriptor = FetchDescriptor<HistoryEntry>(
            predicate: #Predicate { ids.contains($0.originalAssetID) && $0.compressedAt >= date })
        return try modelContext.fetch(descriptor).compactMap(\.record)
    }

    /// `localIdentifier` ассетов, созданных приложением, — сканер помечает их `compressedBySpacely`.
    public func compressedAssetIDs() throws -> Set<String> {
        var descriptor = FetchDescriptor<HistoryEntry>()
        descriptor.propertiesToFetch = [\.resultAssetID]
        return Set(try modelContext.fetch(descriptor).map(\.resultAssetID))
    }

    /// Отмечает, что оригиналы удалены (пользователь подтвердил `deleteAssets`).
    public func markOriginalsDeleted(originalAssetIDs ids: [String]) throws {
        guard !ids.isEmpty else { return }
        let entries = try modelContext.fetch(
            FetchDescriptor<HistoryEntry>(predicate: #Predicate { ids.contains($0.originalAssetID) }))
        for entry in entries {
            entry.isOriginalDeleted = true
        }
        try modelContext.save()
        broadcaster.send()
    }

    /// «Сэкономлено за всё время»: только файлы, оригиналы которых удалены.
    public func statistics() throws -> CompressionStatistics {
        let entries = try modelContext.fetch(
            FetchDescriptor<HistoryEntry>(predicate: #Predicate { $0.isOriginalDeleted }))
        return CompressionStatistics(
            fileCount: entries.count,
            savedBytes: entries.reduce(0) { $0 + max(0, $1.originalSize - $1.resultSize) }
        )
    }
}

extension HistoryEntry {
    func update(from record: CompressionRecord) {
        originalAssetID = record.originalAssetID
        kindRaw = record.kind.rawValue
        originalSize = record.originalSize
        resultSize = record.resultSize
        compressedAt = record.compressedAt
        isOriginalDeleted = record.isOriginalDeleted
    }

    var record: CompressionRecord? {
        guard let kind = MediaKind(rawValue: kindRaw) else { return nil }
        return CompressionRecord(
            originalAssetID: originalAssetID,
            resultAssetID: resultAssetID,
            kind: kind,
            originalSize: originalSize,
            resultSize: resultSize,
            compressedAt: compressedAt,
            isOriginalDeleted: isOriginalDeleted
        )
    }
}
