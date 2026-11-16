import TestSupport
import Testing

@testable import SpacelyCore

struct ExclusionTests {
    let worthIt = SavingsEstimate(originalSize: 100, estimatedSize: 10)
    let notWorthIt = SavingsEstimate(originalSize: 100, estimatedSize: 95)

    @Test func ordinaryFileIsSelected() {
        let item = MediaItem.sampleVideo()
        #expect(ExclusionReason.reasons(for: item, estimate: worthIt).isEmpty)
        #expect(ExclusionSettings.default.isSelectedByDefault(item, estimate: worthIt))
    }

    @Test func lowSavingsIsExcluded() {
        let item = MediaItem.sampleVideo()
        #expect(ExclusionReason.reasons(for: item, estimate: notWorthIt) == [.lowSavings])
        #expect(!ExclusionSettings.default.isSelectedByDefault(item, estimate: notWorthIt))
    }

    static let traitCases: [(MediaTraits, ExclusionReason)] = [
        (.slowMotion, .slowMotion),
        (.cinematic, .cinematic),
        (.spatial, .spatial),
        (.sharedAlbum, .sharedAlbum),
        (.compressedBySpacely, .alreadyCompressed),
    ]

    @Test(arguments: traitCases)
    func traitIsExcludedByDefault(trait: MediaTraits, reason: ExclusionReason) {
        let item = MediaItem.sampleVideo(traits: [trait, .hdr])
        #expect(ExclusionReason.reasons(for: item, estimate: worthIt) == [reason])
        #expect(!ExclusionSettings.default.isSelectedByDefault(item, estimate: worthIt))

        // Пользователь отключил это исключение в настройках.
        var settings = ExclusionSettings.default
        settings.activeReasons.remove(reason)
        #expect(settings.isSelectedByDefault(item, estimate: worthIt))
    }

    @Test func otherTraitsDoNotExclude() {
        let item = MediaItem.samplePhoto(traits: [.livePhoto, .hdr, .edited, .screenshot])
        #expect(ExclusionReason.reasons(for: item, estimate: worthIt).isEmpty)
    }

    @Test func everyReasonMustBeDisabledToSelect() {
        let item = MediaItem.sampleVideo(traits: [.slowMotion])
        var settings = ExclusionSettings.default
        settings.activeReasons.remove(.slowMotion)
        #expect(!settings.isSelectedByDefault(item, estimate: notWorthIt))
        settings.activeReasons.remove(.lowSavings)
        #expect(settings.isSelectedByDefault(item, estimate: notWorthIt))
    }
}

struct CompressionBatchTests {
    @Test func progressCountsFinishedJobs() {
        let statuses: [CompressionJob.Status] = [.completed, .alreadyOptimal, .failed, .running, .pending]
        let batch = CompressionBatch(
            id: .init(), createdAt: .now, settings: .init(), saveMode: .replace,
            jobs: statuses.map { CompressionJob(id: .init(), assetID: "a", kind: .photo, status: $0, originalSize: 1) }
        )
        #expect(batch.finishedCount == 3)
        #expect(!batch.isFinished)

        var finished = batch
        for index in finished.jobs.indices where !finished.jobs[index].status.isFinished {
            finished.jobs[index].status = .cancelled
        }
        #expect(finished.isFinished)
    }
}
