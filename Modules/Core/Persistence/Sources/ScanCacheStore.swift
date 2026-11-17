import Foundation
import SpacelyCore
import SwiftData

/// Кэш сканера: метаданные файлов галереи между запусками.
/// Повторное сканирование обновляет только изменившиеся записи.
public actor ScanCacheStore: ModelActor {
    public nonisolated let modelContainer: ModelContainer
    public nonisolated let modelExecutor: any ModelExecutor

    public init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    }

    /// Все файлы из кэша. Записи с неизвестными значениями (из будущих версий) пропускаются.
    public func items() throws -> [MediaItem] {
        try modelContext.fetch(FetchDescriptor<CachedAsset>()).compactMap(\.item)
    }

    /// Файлы с этими `localIdentifier`, которые есть в кэше.
    public func items(ids: [String]) throws -> [MediaItem] {
        guard !ids.isEmpty else { return [] }
        return try modelContext.fetch(FetchDescriptor<CachedAsset>(predicate: #Predicate { ids.contains($0.assetID) }))
            .compactMap(\.item)
    }

    public func count() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<CachedAsset>())
    }

    /// Добавляет новые файлы и обновляет существующие (по `MediaItem.id`).
    public func upsert(_ items: [MediaItem]) throws {
        guard !items.isEmpty else { return }
        let ids = items.map(\.id)
        let existing = try modelContext.fetch(
            FetchDescriptor<CachedAsset>(predicate: #Predicate { ids.contains($0.assetID) }))
        var byID = Dictionary(existing.map { ($0.assetID, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Date.now
        for item in items {
            let record: CachedAsset
            if let found = byID[item.id] {
                record = found
            } else {
                record = CachedAsset(assetID: item.id)
                modelContext.insert(record)
                byID[item.id] = record
            }
            record.update(from: item, at: now)
        }
        try modelContext.save()
    }

    /// Удаляет файлы, которых больше нет в галерее.
    public func remove(ids: [String]) throws {
        guard !ids.isEmpty else { return }
        try modelContext.delete(model: CachedAsset.self, where: #Predicate { ids.contains($0.assetID) })
        try modelContext.save()
    }

    /// Полная очистка — перед повторным сканированием с нуля.
    public func removeAll() throws {
        try modelContext.delete(model: CachedAsset.self)
        try modelContext.save()
    }
}

extension CachedAsset {
    func update(from item: MediaItem, at date: Date) {
        kindRaw = item.kind.rawValue
        photoFormatRaw = item.photoFormat?.rawValue
        pixelWidth = item.pixelWidth
        pixelHeight = item.pixelHeight
        duration = item.duration
        fileSize = item.fileSize
        pairedVideoSize = item.pairedVideoSize
        isFileSizeEstimated = item.isFileSizeEstimated
        creationDate = item.creationDate
        traitsRaw = item.traits.rawValue
        updatedAt = date
    }

    var item: MediaItem? {
        guard let kind = MediaKind(rawValue: kindRaw) else { return nil }
        return MediaItem(
            id: assetID,
            kind: kind,
            photoFormat: photoFormatRaw.flatMap(PhotoFormat.init(rawValue:)),
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            duration: duration,
            fileSize: fileSize,
            pairedVideoSize: pairedVideoSize,
            isFileSizeEstimated: isFileSizeEstimated,
            creationDate: creationDate,
            traits: MediaTraits(rawValue: traitsRaw)
        )
    }
}
