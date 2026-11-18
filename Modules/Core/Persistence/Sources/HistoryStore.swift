import Foundation
import SpacelyCore
import SwiftData

/// Compressed files history: excludes already compressed files from scanning and powers the all-time savings.
public actor HistoryStore: ModelActor {
    public nonisolated let modelContainer: ModelContainer
    public nonisolated let modelExecutor: any ModelExecutor
    private nonisolated let broadcaster = ChangeBroadcaster()

    /// One instance per process: the scanner learns about new queue records via `changes()`.
    public init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    }

    /// Emitted after every change made through this instance. The scanner rereads `compressedAssetIDs()` on it, so a
    /// file just created by the queue is marked as already compressed.
    public nonisolated func changes() -> AsyncStream<Void> {
        broadcaster.stream()
    }

    /// Upserts by `resultAssetID`.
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

    /// Newest first.
    public func records() throws -> [CompressionRecord] {
        let descriptor = FetchDescriptor<HistoryEntry>(sortBy: [SortDescriptor(\.compressedAt, order: .reverse)])
        return try modelContext.fetch(descriptor).compactMap(\.record)
    }

    /// Lets the queue find files that were saved to the library right before the app was terminated.
    public func records(originalAssetIDs ids: [String], since date: Date) throws -> [CompressionRecord] {
        guard !ids.isEmpty else { return [] }
        let descriptor = FetchDescriptor<HistoryEntry>(
            predicate: #Predicate { ids.contains($0.originalAssetID) && $0.compressedAt >= date })
        return try modelContext.fetch(descriptor).compactMap(\.record)
    }

    public func compressedAssetIDs() throws -> Set<String> {
        var descriptor = FetchDescriptor<HistoryEntry>()
        descriptor.propertiesToFetch = [\.resultAssetID]
        return Set(try modelContext.fetch(descriptor).map(\.resultAssetID))
    }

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

    /// Only files whose originals were deleted.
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
