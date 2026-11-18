import Foundation
import SpacelyCore
import SwiftData
import TestSupport
import Testing

@testable import Persistence

extension PersistenceTests {
    struct HistoryStoreTests {
        let store: HistoryStore

        init() throws {
            store = HistoryStore(modelContainer: try TestContainer.empty())
        }

        func makeRecord(_ index: Int, originalSize: Int64 = 100_000_000, resultSize: Int64 = 10_000_000)
            -> CompressionRecord
        {
            CompressionRecord(
                originalAssetID: "original-\(index)",
                resultAssetID: "result-\(index)",
                kind: .video,
                originalSize: originalSize,
                resultSize: resultSize,
                compressedAt: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + index))
            )
        }

        @Test func changesSignalAfterRecordAndDeletion() async throws {
            var changes = store.changes().makeAsyncIterator()
            try await store.record(makeRecord(1))
            #expect(await changes.next() != nil)
            try await store.markOriginalsDeleted(originalAssetIDs: ["original-1"])
            #expect(await changes.next() != nil)
        }

        @Test func recordsByOriginalSinceDate() async throws {
            for index in 1...3 {
                try await store.record(makeRecord(index))
            }
            let since = Date(timeIntervalSince1970: 1_700_000_002)
            let found = try await store.records(
                originalAssetIDs: ["original-1", "original-2", "original-9"], since: since)
            #expect(found.map(\.resultAssetID) == ["result-2"])
            #expect(try await store.records(originalAssetIDs: [], since: .distantPast).isEmpty)
        }

        @Test func recordsAreNewestFirst() async throws {
            for index in 1...3 {
                try await store.record(makeRecord(index))
            }
            #expect(try await store.records().map(\.resultAssetID) == ["result-3", "result-2", "result-1"])
            #expect(try await store.records().first == makeRecord(3))
        }

        @Test func recordingSameResultUpdates() async throws {
            try await store.record(makeRecord(1))
            try await store.record(makeRecord(1, resultSize: 5_000_000))
            let records = try await store.records()
            #expect(records.count == 1)
            #expect(records.first?.resultSize == 5_000_000)
        }

        @Test func compressedAssetIDsAreResults() async throws {
            try await store.record(makeRecord(1))
            try await store.record(makeRecord(2))
            #expect(try await store.compressedAssetIDs() == ["result-1", "result-2"])
        }

        @Test func statisticsCountOnlyDeletedOriginals() async throws {
            #expect(try await store.statistics() == CompressionStatistics())

            try await store.record(makeRecord(1, originalSize: 100_000_000, resultSize: 10_000_000))
            try await store.record(makeRecord(2, originalSize: 50_000_000, resultSize: 20_000_000))
            try await store.record(makeRecord(3, originalSize: 70_000_000, resultSize: 7_000_000))
            // Copy mode: the originals are still there, so no space was freed.
            #expect(try await store.statistics() == CompressionStatistics())

            try await store.markOriginalsDeleted(originalAssetIDs: ["original-1", "original-2", "missing"])
            #expect(try await store.statistics() == CompressionStatistics(fileCount: 2, savedBytes: 120_000_000))
        }
    }
}
