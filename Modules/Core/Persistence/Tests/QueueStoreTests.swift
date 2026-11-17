import Foundation
import SpacelyCore
import SwiftData
import TestSupport
import Testing

@testable import Persistence

extension PersistenceTests {
    struct QueueStoreTests {
        let store: QueueStore

        init() throws {
            store = QueueStore(modelContainer: try TestContainer.empty())
        }

        func makeBatch(
            createdAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
            statuses: [CompressionJob.Status] = [.pending, .pending, .pending]
        ) -> CompressionBatch {
            var settings = CompressionSettings(preset: .maximum)
            settings.removesLocation = true
            return CompressionBatch(
                id: UUID(),
                createdAt: createdAt,
                settings: settings,
                saveMode: .copy,
                jobs: statuses.enumerated().map { index, status in
                    CompressionJob(
                        id: UUID(), assetID: "asset-\(index)", kind: index.isMultiple(of: 2) ? .video : .photo,
                        status: status, originalSize: Int64(index + 1) * 1_000_000)
                }
            )
        }

        @Test func saveAndReadKeepsOrderAndSettings() async throws {
            let batch = makeBatch()
            try await store.save(batch)
            #expect(try await store.batch(id: batch.id) == batch)
            #expect(try await store.batch(id: UUID()) == nil)
        }

        @Test func updateJobPersistsResult() async throws {
            var batch = makeBatch()
            try await store.save(batch)

            batch.jobs[1].status = .completed
            batch.jobs[1].resultSize = 300_000
            batch.jobs[1].resultAssetID = "result-1"
            batch.jobs[2].status = .failed
            batch.jobs[2].failureMessage = "Недостаточно места"
            try await store.update(batch.jobs[1])
            try await store.update(batch.jobs[2])

            let saved = try #require(try await store.batch(id: batch.id))
            #expect(saved == batch)
            #expect(saved.finishedCount == 2)
        }

        @Test func updatingUnknownJobThrows() async throws {
            let job = CompressionJob(id: UUID(), assetID: "a", kind: .photo, originalSize: 1)
            await #expect(throws: QueueStoreError.jobNotFound(job.id)) {
                try await store.update(job)
            }
        }

        @Test func unfinishedBatchIsTheLatestWithPendingJobs() async throws {
            #expect(try await store.unfinishedBatch() == nil)

            let finished = makeBatch(createdAt: .init(timeIntervalSince1970: 3_000), statuses: [.completed, .failed])
            let older = makeBatch(createdAt: .init(timeIntervalSince1970: 1_000), statuses: [.completed, .pending])
            let newer = makeBatch(createdAt: .init(timeIntervalSince1970: 2_000), statuses: [.running, .pending])
            for batch in [finished, older, newer] {
                try await store.save(batch)
            }
            #expect(try await store.unfinishedBatch()?.id == newer.id)

            try await store.deleteBatch(id: newer.id)
            #expect(try await store.unfinishedBatch()?.id == older.id)
            #expect(try await store.batch(id: newer.id) == nil)
        }

        @Test func latestBatchIncludesFinished() async throws {
            #expect(try await store.latestBatch() == nil)
            let older = makeBatch(createdAt: .init(timeIntervalSince1970: 1_000), statuses: [.pending])
            let finished = makeBatch(createdAt: .init(timeIntervalSince1970: 2_000), statuses: [.completed, .failed])
            try await store.save(older)
            try await store.save(finished)
            #expect(try await store.latestBatch() == finished)
        }

        @Test func interruptedJobsStartOver() async throws {
            let batch = makeBatch(statuses: [.completed, .running, .pending])
            try await store.save(batch)
            try await store.resetInterruptedJobs(batchID: batch.id)

            let saved = try #require(try await store.batch(id: batch.id))
            #expect(saved.jobs.map(\.status) == [.completed, .pending, .pending])
        }

        @Test func savingAgainReplacesJobs() async throws {
            var batch = makeBatch(statuses: [.pending, .pending, .pending])
            try await store.save(batch)
            batch.jobs.removeLast()
            batch.saveMode = .replace
            try await store.save(batch)

            #expect(try await store.batch(id: batch.id) == batch)
        }
    }
}
