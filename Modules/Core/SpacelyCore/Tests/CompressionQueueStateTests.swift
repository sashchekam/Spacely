import Foundation
import TestSupport
import Testing

@testable import SpacelyCore

struct CompressionQueueStateTests {
    func job(_ status: CompressionJob.Status, size: Int64, result: Int64? = nil) -> CompressionJob {
        CompressionJob(
            id: UUID(), assetID: UUID().uuidString, kind: .photo, status: status, originalSize: size, resultSize: result
        )
    }

    @Test func progressIsWeightedBySizeAndCountsOnlyCompression() {
        let done = job(.completed, size: 300, result: 100)
        let compressing = job(.running, size: 400)
        let downloading = job(.running, size: 200)
        let pending = job(.pending, size: 100)
        let batch = CompressionBatch(
            id: UUID(), createdAt: .now, settings: CompressionSettings(), saveMode: .copy,
            jobs: [done, compressing, downloading, pending])
        let state = CompressionQueueState(
            status: .running, batch: batch,
            activeJobs: [compressing.id: .compressing(0.5), downloading.id: .downloading(0.9)])

        // (300 + 400 × 0,5) / 1000
        #expect(state.fractionCompleted == 0.5)
        #expect(CompressionQueueState.idle.fractionCompleted == 0)
        #expect(batch.savedBytes == 200)
        #expect(batch.completedJobs == [done])
    }

    @Test func queueSkipsOnlyGIF() {
        var settings = CompressionSettings()
        #expect(MediaItem.samplePhoto().queueRestriction(settings: settings) == nil)
        #expect(MediaItem.sampleVideo(traits: .hdr).queueRestriction(settings: settings) == nil)
        #expect(MediaItem.samplePhoto(traits: .livePhoto).queueRestriction(settings: settings) == nil)
        #expect(MediaItem.sampleVideo(traits: .slowMotion).queueRestriction(settings: settings) == nil)
        #expect(MediaItem.samplePhoto(format: .gif).queueRestriction(settings: settings) == .unsupportedFormat)

        settings.keepsLivePhotos = false
        #expect(MediaItem.samplePhoto(traits: .livePhoto).queueRestriction(settings: settings) == nil)
    }

    @Test func failureMessages() {
        #expect(CompressionJob.failureMessage(for: LibraryError.assetNotFound) == "Файла больше нет в галерее")
        #expect(
            CompressionJob.failureMessage(for: CompressionError.invalidResult("другая длительность"))
                == "Результат не прошёл проверку: другая длительность")
        let space = CompressionJob.failureMessage(
            for: LibraryError.insufficientSpace(required: 1_500_000_000, available: 700_000_000))
        #expect(space.hasPrefix("Не хватает места: нужно ≈ 1"))
        #expect(space.contains("свободно 700"))
    }
}
