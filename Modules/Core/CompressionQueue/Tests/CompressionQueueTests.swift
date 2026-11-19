import Foundation
import Persistence
import SpacelyCore
import SwiftData
import TestSupport
import Testing

@testable import CompressionQueue

/// Serialized: the tests share one SwiftData container (see `TestContainer`).
@Suite(.serialized, .timeLimit(.minutes(1)))
struct CompressionQueueTests {
    let analytics = AnalyticsRecorder()
    let container: ModelContainer
    let history: HistoryStore
    let store: QueueStore
    let workspace: URL

    init() throws {
        container = try TestContainer.empty()
        history = HistoryStore(modelContainer: container)
        store = QueueStore(modelContainer: container)
        workspace = try MediaFixtures.makeDirectory()
    }

    func makeQueue(
        _ media: FakeMedia,
        activity: FakeActivity = FakeActivity(),
        diskSpace: DiskSpaceProvider = .fixed(1_000_000_000_000),
        thermal: ThermalMonitor = .normal,
        maxPhotos: Int = 4
    ) -> CompressionQueue {
        CompressionQueue(
            modelContainer: container,
            history: history,
            services: media.services(
                outputDirectory: workspace, activity: activity, diskSpace: diskSpace, thermal: thermal),
            analytics: analytics.client,
            configuration: CompressionQueue.Configuration(
                workspace: workspace, maxConcurrentPhotos: maxPhotos, publishInterval: .milliseconds(5))
        )
    }

    func leftoverFiles() -> [String] {
        let enumerator = FileManager.default.enumerator(at: workspace, includingPropertiesForKeys: [.isRegularFileKey])
        return (enumerator?.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .map(\.lastPathComponent)
    }

    static func finished(_ state: CompressionQueueState) -> Bool { state.status == .finished }

    static func estimate(_ item: MediaItem) throws -> Int64 {
        try #require(SavingsEstimator().estimate(for: item)).estimatedSize
    }

    // MARK: - Batch processing

    @Test func compressesBatchSavesResultsAndRecordsHistory() async throws {
        let items: [MediaItem] = [.samplePhoto(id: "p1"), .sampleScreenshot(id: "s1"), .sampleVideo(id: "v1")]
        let media = FakeMedia(items)
        let activity = FakeActivity()
        let queue = makeQueue(media, activity: activity)
        var settings = CompressionSettings()
        settings.removesLocation = true

        let batch = try await queue.enqueue(items, settings: settings, saveMode: .copy)
        let state = try await queue.state(where: Self.finished)

        let finished = try #require(state.batch)
        #expect(finished.id == batch.id)
        #expect(finished.jobs.map(\.status) == [.completed, .completed, .completed])
        #expect(finished.jobs.map(\.resultAssetID) == ["result-p1", "result-s1", "result-v1"])
        #expect(finished.jobs.map(\.resultSize) == items.map { Optional($0.fileSize / 4) })
        #expect(finished.savedBytes == items.reduce(0) { $0 + $1.fileSize - $1.fileSize / 4 })
        #expect(state.fractionCompleted == 1)
        #expect(state.activeJobs.isEmpty)

        let saves = media.calls.saves
        #expect(Set(saves.map(\.originalAssetID)) == ["p1", "s1", "v1"])
        #expect(saves.allSatisfy { $0.removesLocation })
        #expect(saves.first { $0.originalAssetID == "v1" }?.kind == .video)
        #expect(media.calls.traits["s1"] == .screenshot)
        #expect(media.calls.loads.allSatisfy { !$0.allowsDownload })

        #expect(try await history.compressedAssetIDs() == ["result-p1", "result-s1", "result-v1"])
        #expect(try await store.batch(id: batch.id) == finished)
        #expect(activity.begins == 1)
        #expect(activity.ends == 1)
        #expect(leftoverFiles().isEmpty)
    }

    @Test func oneFailureDoesNotStopTheQueueAndRetryProcessesOnlyFailed() async throws {
        let items: [MediaItem] = [
            .samplePhoto(id: "optimal"), .samplePhoto(id: "flaky"), .samplePhoto(id: "ok"), .sampleVideo(id: "gone"),
        ]
        let media = FakeMedia(
            items,
            behaviors: [
                "optimal": .init(isAlreadyOptimal: true),
                "flaky": .init(failures: 1),
                "gone": .init(isMissing: true),
            ])
        let queue = makeQueue(media)

        try await queue.enqueue(items, settings: CompressionSettings(), saveMode: .copy)
        let first = try #require(try await queue.state(where: Self.finished).batch)

        #expect(first.jobs.map(\.status) == [.alreadyOptimal, .failed, .completed, .failed])
        #expect(first.jobs[0].resultSize == items[0].fileSize)
        #expect(first.jobs[1].failureMessage == "Ошибка кодирования: тестовая ошибка")
        #expect(first.jobs[3].failureMessage == "Файла больше нет в галерее")
        #expect(first.failedJobs.map(\.assetID) == ["flaky", "gone"])
        #expect(try await history.compressedAssetIDs() == ["result-ok"])

        await queue.retryFailed()
        let retried = try #require(
            try await queue.state(where: { $0.status == .finished && $0.batch?.jobs[1].status == .completed }).batch)

        #expect(
            analytics.events == [
                .compressionStarted(first), .compressionFinished(jobs: first.jobs),
                .compressionFinished(jobs: [retried.jobs[1], retried.jobs[3]]),
            ])
        #expect(retried.jobs.map(\.status) == [.alreadyOptimal, .completed, .completed, .failed])
        #expect(retried.jobs[1].failureMessage == nil)
        #expect(media.compressionCount("ok") == 1)
        #expect(media.compressionCount("optimal") == 1)
        #expect(try await history.compressedAssetIDs() == ["result-ok", "result-flaky"])
        #expect(leftoverFiles().isEmpty)
    }

    @Test func compressesOneVideoAndUpToFourPhotosAtOnce() async throws {
        let photos = (1...6).map { MediaItem.samplePhoto(id: "p\($0)") }
        let videos = (1...2).map { MediaItem.sampleVideo(id: "v\($0)") }
        let items = videos + photos
        let media = FakeMedia(
            items, behaviors: Dictionary(uniqueKeysWithValues: items.map { ($0.id, .init(isGated: true)) }))
        let queue = makeQueue(media)

        try await queue.enqueue(items, settings: CompressionSettings(), saveMode: .copy)
        try await eventually("4 фото и 1 видео в работе") {
            media.runningCount(.photo) == 4 && media.runningCount(.video) == 1
        }
        let running = try await queue.state { $0.activeJobs.values.contains(.compressing(0.5)) }
        #expect(running.status == .running)
        #expect(running.activeJobs.count == 5)
        try await Task.sleep(for: .milliseconds(50))
        #expect(media.runningCount(.photo) == 4)
        #expect(media.runningCount(.video) == 1)

        media.releaseAll()
        let state = try await queue.state(where: Self.finished)

        #expect(state.batch?.completedJobs.count == 8)
        #expect(media.maxRunningCount(.photo) == 4)
        #expect(media.maxRunningCount(.video) == 1)
    }

    // MARK: - iCloud and free space

    @Test func downloadsOriginalFromICloudAfterCheckingSpace() async throws {
        let item = MediaItem.samplePhoto(id: "cloud")
        let media = FakeMedia([item], behaviors: ["cloud": .init(isInCloud: true)])
        let queue = makeQueue(media)

        try await queue.enqueue([item], settings: CompressionSettings(), saveMode: .copy)
        let state = try await queue.state(where: Self.finished)

        #expect(state.batch?.jobs.first?.status == .completed)
        #expect(
            media.calls.loads == [
                FakeMedia.Load(id: "cloud", allowsDownload: false), FakeMedia.Load(id: "cloud", allowsDownload: true),
            ])
    }

    @Test func doesNotDownloadWhenThereIsNoSpaceForTheOriginal() async throws {
        let item = MediaItem.samplePhoto(id: "cloud")
        let media = FakeMedia([item], behaviors: ["cloud": .init(isInCloud: true)])
        // Enough space for the result but not for downloading the original.
        let available = CompressionRules.freeSpaceReserve + (try Self.estimate(item)) + item.fileSize - 1
        let queue = makeQueue(media, diskSpace: .fixed(available))

        try await queue.enqueue([item], settings: CompressionSettings(), saveMode: .copy)
        let job = try #require(try await queue.state(where: Self.finished).batch?.jobs.first)

        #expect(job.status == .failed)
        #expect(job.failureMessage?.hasPrefix("Не хватает места") == true)
        #expect(media.calls.loads == [FakeMedia.Load(id: "cloud", allowsDownload: false)])
    }

    @Test func fileWaitsForSpaceWhileOthersAreCompressing() async throws {
        let first = MediaItem.samplePhoto(id: "first")
        let second = MediaItem.samplePhoto(id: "second")
        let media = FakeMedia(
            [first, second], behaviors: ["first": .init(isGated: true), "second": .init(isGated: true)])
        // Enough space for one result but not for two at once.
        let estimate = try Self.estimate(first)
        let queue = makeQueue(media, diskSpace: .fixed(CompressionRules.freeSpaceReserve + estimate * 3 / 2))

        // Both files start together; whichever reserves space first, the other must wait.
        try await queue.enqueue([first, second], settings: CompressionSettings(), saveMode: .copy)
        try await eventually("один файл сжимается, второй отложен") {
            let statuses = try await store.unfinishedBatch()?.jobs.map(\.status) ?? []
            return media.calls.loads.count == 2 && media.calls.compressions.count == 1 && statuses.contains(.pending)
        }
        try await Task.sleep(for: .milliseconds(50))
        // The deferred file waits instead of restarting in a loop.
        #expect(media.calls.loads.count == 2)
        #expect(media.calls.compressions.count == 1)

        media.releaseAll()
        let state = try await queue.state(where: Self.finished)

        #expect(state.batch?.jobs.map(\.status) == [.completed, .completed])
        #expect(media.calls.loads.count == 3)
        #expect(leftoverFiles().isEmpty)
    }

    @Test func fileThatDoesNotFitAloneFails() async throws {
        let item = MediaItem.sampleVideo(id: "big")
        let media = FakeMedia([item])
        let queue = makeQueue(media, diskSpace: .fixed(CompressionRules.freeSpaceReserve))

        try await queue.enqueue([item], settings: CompressionSettings(), saveMode: .copy)
        let job = try #require(try await queue.state(where: Self.finished).batch?.jobs.first)

        #expect(job.status == .failed)
        #expect(job.failureMessage?.hasPrefix("Не хватает места") == true)
        #expect(media.calls.compressions.isEmpty)
        #expect(leftoverFiles().isEmpty)
    }

    // MARK: - Overheating and background

    @Test func overheatingPausesAndCoolingResumes() async throws {
        let item = MediaItem.sampleVideo(id: "v1")
        let media = FakeMedia([item], behaviors: ["v1": .init(isGated: true)])
        let thermal = FakeThermal()
        let activity = FakeActivity()
        let queue = makeQueue(media, activity: activity, thermal: thermal.monitor)

        let batch = try await queue.enqueue([item], settings: CompressionSettings(), saveMode: .copy)
        try await eventually("видео сжимается") { media.runningCount(.video) == 1 }

        thermal.set(overheated: true)
        let paused = try await queue.state { $0.status == .paused(.overheated) }
        #expect(paused.batch?.finishedCount == 0)
        try await eventually("сжатие отменено, файл вернулся в очередь") {
            let status = try await store.batch(id: batch.id)?.jobs.first?.status
            return media.runningCount(.video) == 0 && status == .pending
        }
        #expect(activity.ends == 1)

        media.release("v1")
        thermal.set(overheated: false)
        let state = try await queue.state(where: Self.finished)

        #expect(state.batch?.jobs.first?.status == .completed)
        #expect(media.compressionCount("v1") == 2)
        #expect(activity.begins == 2)
        #expect(activity.ends == 2)
        #expect(leftoverFiles().isEmpty)
    }

    @Test func doesNotStartWhileOverheated() async throws {
        let item = MediaItem.samplePhoto(id: "p1")
        let media = FakeMedia([item])
        let thermal = FakeThermal(overheated: true)
        let queue = makeQueue(media, thermal: thermal.monitor)

        try await queue.enqueue([item], settings: CompressionSettings(), saveMode: .copy)
        _ = try await queue.state { $0.status == .paused(.overheated) }
        await queue.resume()
        try await Task.sleep(for: .milliseconds(50))
        #expect(media.calls.loads.isEmpty)
        #expect(analytics.events.filter { $0.name == "compression_paused" } == [.compressionPaused(.overheated)])

        thermal.set(overheated: false)
        _ = try await queue.state(where: Self.finished)
        #expect(analytics.events.filter { $0.name == "compression_resumed" } == [.compressionResumed(.overheated)])
    }

    @Test func backgroundExpirationPausesUntilTheAppIsActive() async throws {
        let item = MediaItem.samplePhoto(id: "p1")
        let media = FakeMedia([item], behaviors: ["p1": .init(isGated: true)])
        let activity = FakeActivity()
        let queue = makeQueue(media, activity: activity)

        try await queue.enqueue([item], settings: CompressionSettings(), saveMode: .copy)
        try await eventually("фото сжимается") { media.runningCount(.photo) == 1 }

        activity.expire()
        _ = try await queue.state { $0.status == .paused(.backgroundTimeExpired) }
        try await eventually("сжатие отменено") { media.runningCount(.photo) == 0 }
        #expect(activity.ends == 1)

        media.release("p1")
        activity.becomeActive()
        let state = try await queue.state(where: Self.finished)

        #expect(state.batch?.jobs.first?.status == .completed)
        #expect(activity.begins == 2)
    }

    // MARK: - Relaunch

    @Test func interruptedBatchWaitsForResumeAndKeepsSavedFiles() async throws {
        let createdAt = Date.now.addingTimeInterval(-60)
        let screenshot = MediaItem.sampleScreenshot(id: "s1")
        let items: [MediaItem] = [
            .samplePhoto(id: "done"), .samplePhoto(id: "saved"), screenshot, .samplePhoto(id: "p2"),
        ]
        try await ScanCacheStore(modelContainer: container).upsert(items)
        let batch = CompressionBatch(
            id: UUID(), createdAt: createdAt, settings: CompressionSettings(), saveMode: .replace,
            jobs: [
                CompressionJob(
                    id: UUID(), assetID: "done", kind: .photo, status: .completed, originalSize: 2_500_000,
                    resultSize: 600_000, resultAssetID: "result-done"),
                // Saved to the library, but the status wasn't persisted.
                CompressionJob(id: UUID(), assetID: "saved", kind: .photo, status: .running, originalSize: 2_500_000),
                CompressionJob(id: UUID(), assetID: "s1", kind: .photo, status: .running, originalSize: 2_000_000),
                CompressionJob(id: UUID(), assetID: "p2", kind: .photo, status: .pending, originalSize: 2_500_000),
            ])
        try await store.save(batch)
        try await history.record(
            CompressionRecord(
                originalAssetID: "saved", resultAssetID: "result-saved", kind: .photo, originalSize: 2_500_000,
                resultSize: 700_000, compressedAt: .now))
        // An earlier compression of the same original (before this batch) doesn't count.
        try await history.record(
            CompressionRecord(
                originalAssetID: "p2", resultAssetID: "result-old", kind: .photo, originalSize: 2_500_000,
                resultSize: 700_000, compressedAt: createdAt.addingTimeInterval(-3600)))
        let junk = workspace.appending(path: "Originals/junk.jpeg")
        try FileManager.default.createDirectory(
            at: junk.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("недописанный".utf8).write(to: junk)

        let media = FakeMedia(items)
        let queue = makeQueue(media)
        let interrupted = try await queue.state { $0.status == .paused(.interrupted) }

        let restored = try #require(interrupted.batch)
        #expect(restored.jobs.map(\.status) == [.completed, .completed, .pending, .pending])
        #expect(restored.jobs[1].resultAssetID == "result-saved")
        #expect(restored.jobs[1].resultSize == 700_000)
        #expect(restored.finishedCount == 2)
        #expect(!FileManager.default.fileExists(atPath: junk.path()))
        #expect(try await store.batch(id: batch.id)?.jobs.map(\.status) == restored.jobs.map(\.status))
        try await Task.sleep(for: .milliseconds(50))
        #expect(media.calls.compressions.isEmpty)

        await queue.resume()
        let state = try await queue.state(where: Self.finished)

        #expect(state.batch?.jobs.map(\.status) == [.completed, .completed, .completed, .completed])
        #expect(media.calls.compressions.sorted() == ["p2", "s1"])
        // Traits come from the scanner cache: the screenshot rule applies.
        #expect(media.calls.traits["s1"] == .screenshot)
    }

    @Test func finishedBatchSurvivesRestartUntilClosed() async throws {
        let item = MediaItem.samplePhoto(id: "p1")
        let media = FakeMedia([item])
        let first = makeQueue(media)
        try await first.enqueue([item], settings: CompressionSettings(), saveMode: .replace)
        let finished = try await first.state(where: Self.finished)

        let relaunched = makeQueue(media)
        let restored = try await relaunched.state { $0.batch != nil }
        #expect(restored.status == .finished)
        #expect(restored.batch == finished.batch)

        await relaunched.close()
        let closed = try await relaunched.state { $0.status == .idle }
        #expect(closed.batch == nil)
        #expect(try await store.latestBatch() == nil)
    }

    // MARK: - User actions

    @Test func cancelKeepsCompressedFilesAndSkipsTheRest() async throws {
        let items = (1...3).map { MediaItem.samplePhoto(id: "p\($0)") }
        let media = FakeMedia(items, behaviors: ["p2": .init(isGated: true)])
        let queue = makeQueue(media, maxPhotos: 1)

        let batch = try await queue.enqueue(items, settings: CompressionSettings(), saveMode: .copy)
        try await eventually("второй файл сжимается") {
            media.runningCount(.photo) == 1 && media.compressionCount("p2") == 1
        }

        await queue.cancel()
        let state = try await queue.state(where: Self.finished)

        #expect(state.batch?.jobs.map(\.status) == [.completed, .cancelled, .cancelled])
        #expect(try await store.batch(id: batch.id)?.jobs.map(\.status) == [.completed, .cancelled, .cancelled])
        #expect(media.calls.compressions == ["p1", "p2"])
        #expect(leftoverFiles().isEmpty)
    }

    @Test func deletesOriginalsOfCompressedFilesOnly() async throws {
        let items: [MediaItem] = [.samplePhoto(id: "p1"), .samplePhoto(id: "optimal"), .sampleVideo(id: "v1")]
        let media = FakeMedia(items, behaviors: ["optimal": .init(isAlreadyOptimal: true)])
        let queue = makeQueue(media)
        try await queue.enqueue(items, settings: CompressionSettings(), saveMode: .replace)
        _ = try await queue.state(where: Self.finished)

        media.declinesDeletion = true
        await #expect(throws: LibraryError.deletionDeclined) {
            try await queue.deleteOriginals()
        }
        #expect(try await history.statistics() == CompressionStatistics())

        media.declinesDeletion = false
        try await queue.deleteOriginals()

        #expect(analytics.events.filter { $0.name == "originals_deleted" } == [.originalsDeleted(count: 2)])
        #expect(media.calls.deletions == [["p1", "v1"], ["p1", "v1"]])
        let statistics = try await history.statistics()
        #expect(statistics.fileCount == 2)
        #expect(
            statistics.savedBytes == items[0].fileSize - items[0].fileSize / 4 + items[2].fileSize - items[2].fileSize
                / 4)
    }

    @Test func enqueueSkipsUnsupportedFilesAndRejectsSecondBatch() async throws {
        let live = MediaItem.sampleLivePhoto(id: "live")
        let slowMotion = MediaItem.sampleVideo(id: "slowmo", traits: .slowMotion)
        let gif = MediaItem.samplePhoto(id: "gif", format: .gif)
        let photo = MediaItem.samplePhoto(id: "p1")
        let media = FakeMedia([live, slowMotion, gif, photo], behaviors: ["p1": .init(isGated: true)])
        let queue = makeQueue(media)

        let batch = try await queue.enqueue(
            [live, slowMotion, gif, photo, photo], settings: CompressionSettings(), saveMode: .copy)
        #expect(batch.jobs.map(\.assetID) == ["live", "slowmo", "p1"])

        await #expect(throws: CompressionQueueError.batchInProgress) {
            try await queue.enqueue([photo], settings: CompressionSettings(), saveMode: .copy)
        }
        media.release("p1")
        _ = try await queue.state(where: Self.finished)

        await #expect(throws: CompressionQueueError.nothingToCompress) {
            try await queue.enqueue([gif], settings: CompressionSettings(), saveMode: .copy)
        }
    }

    /// GIFs (skipped) and duplicates don't count towards `CompressionRules.maxBatchSize`.
    @Test func enqueueRejectsTooManyFiles() async throws {
        let photos = (1...CompressionRules.maxBatchSize + 1).map { MediaItem.samplePhoto(id: "p\($0)") }
        let gif = MediaItem.samplePhoto(id: "gif", format: .gif)
        let media = FakeMedia(photos + [gif])
        let queue = makeQueue(media)

        await #expect(throws: CompressionQueueError.tooManyFiles) {
            try await queue.enqueue(photos, settings: CompressionSettings(), saveMode: .copy)
        }
        #expect(media.calls.compressions.isEmpty)

        let allowed = Array(photos.prefix(CompressionRules.maxBatchSize))
        let batch = try await queue.enqueue(
            allowed + [gif, allowed[0]], settings: CompressionSettings(), saveMode: .copy)
        #expect(batch.jobs.map(\.assetID) == allowed.map(\.id))
        _ = try await queue.state(where: Self.finished)
    }

    // MARK: - Live Photos and slow-motion video

    @Test func livePhotoIsCompressedAndSavedAsPair() async throws {
        let live = MediaItem.sampleLivePhoto(id: "live")
        let media = FakeMedia([live])
        let queue = makeQueue(media)

        try await queue.enqueue([live], settings: CompressionSettings(), saveMode: .replace)
        let state = try await queue.state(where: Self.finished)

        let job = try #require(state.batch?.jobs.first)
        #expect(job.status == .completed)
        #expect(job.originalSize == live.fileSize)
        #expect(job.resultSize == live.primaryFileSize / 4 + live.pairedVideoSize / 4)
        #expect(media.calls.compressions == ["live", "live#video"])
        let save = try #require(media.calls.saves.first)
        #expect(save.kind == .photo)
        #expect(save.fileURL.pathExtension == "heic")
        #expect(save.pairedVideoURL?.pathExtension == "mov")
        #expect(leftoverFiles().isEmpty)
    }

    @Test func livePhotoBecomesStillWithoutKeepingLivePhotos() async throws {
        let live = MediaItem.sampleLivePhoto(id: "live")
        let media = FakeMedia([live])
        let queue = makeQueue(media)
        var settings = CompressionSettings()
        settings.keepsLivePhotos = false

        try await queue.enqueue([live], settings: settings, saveMode: .replace)
        let state = try await queue.state(where: Self.finished)

        let job = try #require(state.batch?.jobs.first)
        #expect(job.status == .completed)
        // The video isn't saved, so the savings include it entirely.
        #expect(job.resultSize == live.primaryFileSize / 4)
        #expect(media.calls.compressions == ["live"])
        #expect(media.calls.saves.first?.pairedVideoURL == nil)
        #expect(leftoverFiles().isEmpty)
    }

    @Test func livePhotoPairFollowsNinetyPercentRuleAsWhole() async throws {
        let live = MediaItem.sampleLivePhoto(id: "live")
        let media = FakeMedia([live], behaviors: ["live": .init(isAlreadyOptimal: true)])
        let queue = makeQueue(media)

        try await queue.enqueue([live], settings: CompressionSettings(), saveMode: .replace)
        let state = try await queue.state(where: Self.finished)

        let job = try #require(state.batch?.jobs.first)
        #expect(job.status == .alreadyOptimal)
        #expect(media.calls.saves.isEmpty)
        #expect(leftoverFiles().isEmpty)
    }

    @Test func slowMotionIsCompressedWithPhotosTimeline() async throws {
        let slowMotion = MediaItem.sampleVideo(id: "slowmo", traits: .slowMotion)
        let media = FakeMedia([slowMotion])
        let queue = makeQueue(media)

        try await queue.enqueue([slowMotion], settings: CompressionSettings(), saveMode: .copy)
        let state = try await queue.state(where: Self.finished)

        #expect(state.batch?.jobs.first?.status == .completed)
        #expect(media.calls.timelines["slowmo"] == FakeMedia.slowMotionTimeline)
        #expect(media.calls.saves.first?.kind == .video)
    }
}
