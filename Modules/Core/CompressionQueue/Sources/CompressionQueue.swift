import Foundation
import Persistence
import SpacelyCore
import SwiftData
import os

/// Compression queue: one batch at a time, state persisted in SwiftData (`QueueStore`).
///
/// Per-file pipeline:
/// 1. Copy the original without downloading (`allowsDownload: false`); if it's iCloud-only, check space
///    including the download and retry with downloading.
/// 2. Check space: estimated result + 500 MB reserve (+ download). The space is reserved for the file while
///    it's in progress; if it's short while other files are still compressing, the file waits for them.
/// 3. Compress into a temporary file and delete the original's copy. A Live Photo (with "Keep Live Photos") is
///    compressed as a pair (`LivePhotoCompressor`), slow-motion video via the Photos composition (`VideoTimeline`).
/// 4. Save to the library with the original's metadata and record it in `HistoryStore`, so the scanner marks the
///    result as already compressed. Once saved, the file can't be cancelled.
///
/// Videos are compressed one at a time (the hardware encoder doesn't scale), photos up to 4 at once. A failed
/// file doesn't stop the queue. On overheating or when background time runs out, running files are cancelled and
/// restarted later; finished ones are kept. After the app is terminated, the batch waits for "Resume"
/// (`.paused(.interrupted)`).
public actor CompressionQueue {
    public struct Services: Sendable {
        public var photoCompressor: any MediaCompressor
        public var videoCompressor: any MediaCompressor
        public var loader: any OriginalLoader
        public var writer: any MediaLibraryWriter
        public var activity: any QueueActivity
        public var diskSpace: DiskSpaceProvider
        public var thermal: ThermalMonitor

        public init(
            photoCompressor: any MediaCompressor,
            videoCompressor: any MediaCompressor,
            loader: any OriginalLoader,
            writer: any MediaLibraryWriter,
            activity: any QueueActivity,
            diskSpace: DiskSpaceProvider = .live,
            thermal: ThermalMonitor = .live
        ) {
            self.photoCompressor = photoCompressor
            self.videoCompressor = videoCompressor
            self.loader = loader
            self.writer = writer
            self.activity = activity
            self.diskSpace = diskSpace
            self.thermal = thermal
        }
    }

    public struct Configuration: Sendable {
        /// Original copies (`Originals/`) and compressor results. Cleared at launch.
        public var workspace: URL
        public var maxConcurrentVideos: Int
        public var maxConcurrentPhotos: Int
        public var tuning: CompressionTuning
        /// A large batch's state isn't broadcast on every percent.
        public var publishInterval: Duration

        public init(
            workspace: URL = CompressionWorkspace.defaultDirectory,
            maxConcurrentVideos: Int = 1,
            maxConcurrentPhotos: Int = 4,
            tuning: CompressionTuning = .default,
            publishInterval: Duration = .milliseconds(100)
        ) {
            self.workspace = workspace
            self.maxConcurrentVideos = maxConcurrentVideos
            self.maxConcurrentPhotos = maxConcurrentPhotos
            self.tuning = tuning
            self.publishInterval = publishInterval
        }
    }

    private let store: QueueStore
    private let history: HistoryStore
    private let cache: ScanCacheStore
    private let services: Services
    private let analytics: AnalyticsClient
    private var attemptJobs = Set<CompressionJob.ID>()
    private let configuration: Configuration
    private let progressEvents: AsyncStream<ProgressEvent>
    private let progressContinuation: AsyncStream<ProgressEvent>.Continuation

    private var preparation: Task<Void, Never>?
    private var monitors: [Task<Void, Never>] = []
    private var status: CompressionQueueState.Status = .idle {
        didSet {
            guard oldValue != status else { return }
            if case .paused(let reason) = status {
                analytics.log(.compressionPaused(reason))
            } else if status == .running, case .paused(let reason) = oldValue {
                analytics.log(.compressionResumed(reason))
            }
        }
    }
    private var batch: CompressionBatch?
    /// Used for estimates (space checks) and traits (screenshot).
    private var items: [String: MediaItem] = [:]
    private var activeJobs: [CompressionJob.ID: JobActivity] = [:]
    private var running: [CompressionJob.ID: RunningJob] = [:]
    /// Estimated result + iCloud download.
    private var reservations: [CompressionJob.ID: Int64] = [:]
    /// A file ran out of space while others were compressing: nothing new starts until one finishes.
    private var waitsForSpace = false
    private var isCancelling = false
    private var isActivityStarted = false
    private var subscribers: [UUID: AsyncStream<CompressionQueueState>.Continuation] = [:]
    private var publishTask: Task<Void, Never>?

    /// - Parameter history: the same instance as the scanner's, so the scanner marks results as already compressed.
    public init(
        modelContainer: ModelContainer,
        history: HistoryStore,
        services: Services,
        analytics: AnalyticsClient = .testValue,
        configuration: Configuration = Configuration()
    ) {
        store = QueueStore(modelContainer: modelContainer)
        cache = ScanCacheStore(modelContainer: modelContainer)
        self.history = history
        self.services = services
        self.analytics = analytics
        self.configuration = configuration
        (progressEvents, progressContinuation) = AsyncStream.makeStream(of: ProgressEvent.self)
    }

    deinit {
        for monitor in monitors {
            monitor.cancel()
        }
        progressContinuation.finish()
    }

    // MARK: - Interface

    /// Only the latest state matters to a subscriber; intermediate ones are dropped.
    public nonisolated func updates() -> AsyncStream<CompressionQueueState> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: CompressionQueueState.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { _ in
            Task { await self.unsubscribe(id) }
        }
        Task { await self.subscribe(id, continuation) }
        return stream
    }

    /// Duplicates and files the queue doesn't take (`MediaItem.queueRestriction`) are skipped.
    @discardableResult
    public func enqueue(_ items: [MediaItem], settings: CompressionSettings, saveMode: SaveMode) async throws
        -> CompressionBatch
    {
        await prepare()
        if let batch, !batch.isFinished { throw CompressionQueueError.batchInProgress }
        var seen = Set<String>()
        let accepted = items.filter { $0.queueRestriction(settings: settings) == nil && seen.insert($0.id).inserted }
        guard !accepted.isEmpty else { throw CompressionQueueError.nothingToCompress }
        guard accepted.count <= CompressionRules.maxBatchSize else { throw CompressionQueueError.tooManyFiles }

        let newBatch = CompressionBatch(
            id: UUID(),
            createdAt: .now,
            settings: settings,
            saveMode: saveMode,
            jobs: accepted.map { CompressionJob(id: UUID(), assetID: $0.id, kind: $0.kind, originalSize: $0.fileSize) }
        )
        let previous = batch
        // The batch occupies the queue right away: enqueueing again while it's being saved gets `batchInProgress`.
        batch = newBatch
        do {
            if let previous {
                try await store.deleteBatch(id: previous.id)
            }
            try await store.save(newBatch)
        } catch {
            batch = previous
            throw error
        }
        attemptJobs = Set(newBatch.jobs.map(\.id))
        analytics.log(.compressionStarted(newBatch))
        self.items = Dictionary(accepted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        Logger.queue.notice("New batch: \(accepted.count) of \(items.count) files")
        run()
        return newBatch
    }

    /// Stays paused if the device is still overheated.
    public func resume() async {
        await prepare()
        guard case .paused = status else { return }
        Logger.queue.notice("Resuming the batch")
        run()
    }

    /// Running files are interrupted (except those already saved to the library); compressed ones are kept.
    public func cancel() async {
        await prepare()
        guard var current = batch, !current.isFinished else { return }
        isCancelling = true
        var cancelled: [CompressionJob] = []
        for index in current.jobs.indices where current.jobs[index].status == .pending {
            current.jobs[index].status = .cancelled
            cancelled.append(current.jobs[index])
        }
        batch = current
        Logger.queue.notice("Stopping: \(cancelled.count) cancelled, \(self.running.count) running")
        for job in running.values {
            job.task.cancel()
        }
        checkCompletion()
        publish(immediately: true)
        for job in cancelled {
            await persist(job)
        }
    }

    public func retryFailed() async {
        await prepare()
        guard status == .finished, var current = batch else { return }
        var retried: [CompressionJob] = []
        for index in current.jobs.indices where current.jobs[index].status == .failed {
            current.jobs[index].status = .pending
            current.jobs[index].failureMessage = nil
            retried.append(current.jobs[index])
        }
        guard !retried.isEmpty else { return }
        Logger.queue.notice("Retrying failed files: \(retried.count)")
        batch = current
        attemptJobs = Set(retried.map(\.id))
        for job in retried {
            await persist(job)
        }
        run()
    }

    /// One system confirmation for all originals. Declining throws `LibraryError.deletionDeclined`.
    public func deleteOriginals() async throws {
        await prepare()
        guard let batch else { return }
        guard batch.isFinished else { throw CompressionQueueError.batchInProgress }
        let ids = batch.completedJobs.map(\.assetID)
        guard !ids.isEmpty else { return }
        let deletedCount = try await services.writer.deleteAssets(withIDs: ids)
        if deletedCount > 0 { analytics.log(.originalsDeleted(count: deletedCount)) }
        do {
            try await history.markOriginalsDeleted(originalAssetIDs: ids)
        } catch {
            Logger.queue.error("Couldn't mark deleted originals: \(error.logSummary, privacy: .public)")
        }
        Logger.queue.notice("Originals deleted: \(ids.count)")
    }

    public func close() async {
        await prepare()
        guard let current = batch, current.isFinished, running.isEmpty else { return }
        batch = nil
        items = [:]
        status = .idle
        publish(immediately: true)
        do {
            try await store.deleteBatch(id: current.id)
        } catch {
            Logger.queue.error("Couldn't delete the batch: \(error.logSummary, privacy: .public)")
        }
    }

    // MARK: - Startup

    private func prepare() async {
        if preparation == nil {
            preparation = Task { await load() }
        }
        await preparation?.value
    }

    private func load() async {
        // Leftovers from the previous launch: no file is in progress yet.
        try? FileManager.default.removeItem(at: configuration.workspace)
        startMonitoring()
        do {
            guard var stored = try await store.latestBatch() else { return }
            if !stored.isFinished {
                attemptJobs = Set(stored.jobs.filter { !$0.status.isFinished }.map(\.id))
                try await store.resetInterruptedJobs(batchID: stored.id)
                stored = try await store.batch(id: stored.id) ?? stored
                stored = await recoverSavedJobs(in: stored)
            }
            if stored.isFinished, !attemptJobs.isEmpty {
                analytics.log(.compressionFinished(jobs: stored.jobs.filter { attemptJobs.contains($0.id) }))
            }
            batch = stored
            status = stored.isFinished ? .finished : .paused(.interrupted)
            let cached = try await cache.items(ids: stored.jobs.map(\.assetID))
            items = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            Logger.queue.notice(
                "Batch from the previous launch: \(stored.finishedCount) of \(stored.jobs.count) done")
        } catch {
            Logger.queue.error("Couldn't read the queue: \(error.logSummary, privacy: .public)")
        }
    }

    /// The file was saved to the library, but the job status wasn't (the app was terminated at that moment). The
    /// history marks the job as completed, otherwise a retry would create a duplicate.
    private func recoverSavedJobs(in batch: CompressionBatch) async -> CompressionBatch {
        var batch = batch
        let unfinished = batch.jobs.filter { !$0.status.isFinished }.map(\.assetID)
        let records: [CompressionRecord]
        do {
            records = try await history.records(originalAssetIDs: unfinished, since: batch.createdAt)
        } catch {
            Logger.queue.error("Couldn't read the history: \(error.logSummary, privacy: .public)")
            return batch
        }
        let byOriginal = Dictionary(records.map { ($0.originalAssetID, $0) }) { first, second in
            first.compressedAt >= second.compressedAt ? first : second
        }
        for index in batch.jobs.indices where !batch.jobs[index].status.isFinished {
            guard let record = byOriginal[batch.jobs[index].assetID] else { continue }
            batch.jobs[index].status = .completed
            batch.jobs[index].resultSize = record.resultSize
            batch.jobs[index].resultAssetID = record.resultAssetID
            await persist(batch.jobs[index])
        }
        return batch
    }

    private func startMonitoring() {
        let thermalChanges = services.thermal.changes()
        let foreground = services.activity.foregroundEvents()
        let progress = progressEvents
        monitors = [
            Task { [weak self] in
                for await overheated in thermalChanges {
                    await self?.thermalStateChanged(overheated: overheated)
                }
            },
            Task { [weak self] in
                for await _ in foreground {
                    await self?.didBecomeActive()
                }
            },
            Task { [weak self] in
                for await event in progress {
                    await self?.apply(event)
                }
            },
        ]
    }

    // MARK: - Queue state

    private func run() {
        guard batch != nil else {
            status = .idle
            publish(immediately: true)
            return
        }
        isCancelling = false
        waitsForSpace = false
        status = services.thermal.isOverheated() ? .paused(.overheated) : .running
        updateActivity()
        schedule()
        publish(immediately: true)
    }

    /// Running files are cancelled and go back to the queue.
    private func pause(_ reason: CompressionQueueState.PauseReason) {
        guard status == .running else { return }
        Logger.queue.notice("Paused: \(String(describing: reason), privacy: .public)")
        status = .paused(reason)
        for job in running.values {
            job.task.cancel()
        }
        updateActivity()
        publish(immediately: true)
    }

    private func thermalStateChanged(overheated: Bool) {
        if overheated {
            pause(.overheated)
        } else if status == .paused(.overheated) {
            run()
        }
    }

    private func didBecomeActive() {
        if status == .paused(.backgroundTimeExpired) {
            run()
        }
    }

    private func activityExpired() {
        pause(.backgroundTimeExpired)
    }

    private func schedule() {
        if status == .running, !isCancelling, !waitsForSpace, let batch {
            var videos = running.values.filter { $0.kind == .video }.count
            var photos = running.count - videos
            for (index, job) in batch.jobs.enumerated() where job.status == .pending {
                if videos >= configuration.maxConcurrentVideos, photos >= configuration.maxConcurrentPhotos {
                    break
                }
                switch job.kind {
                case .video where videos < configuration.maxConcurrentVideos:
                    videos += 1
                    launch(jobAt: index)
                case .photo where photos < configuration.maxConcurrentPhotos:
                    photos += 1
                    launch(jobAt: index)
                default:
                    continue
                }
            }
        }
        checkCompletion()
    }

    private func checkCompletion() {
        guard running.isEmpty, let batch, batch.isFinished, status == .running || isCancelling else { return }
        analytics.log(.compressionFinished(jobs: batch.jobs.filter { attemptJobs.contains($0.id) }))
        status = .finished
        isCancelling = false
        updateActivity()
        publish(immediately: true)
        let completed = batch.completedJobs.count
        let optimal = batch.jobs.filter { $0.status == .alreadyOptimal }.count
        let failed = batch.failedJobs.count
        Logger.queue.notice(
            """
            Batch finished: \(completed) compressed, \(optimal) already optimal, \(failed) failed, \
            \(batch.savedBytes) bytes saved
            """)
    }

    private func updateActivity() {
        if status == .running, !isActivityStarted {
            isActivityStarted = true
            services.activity.begin { [weak self] in
                Task { await self?.activityExpired() }
            }
        } else if status != .running, isActivityStarted {
            isActivityStarted = false
            services.activity.end()
        }
    }

    // MARK: - Job

    private func launch(jobAt index: Int) {
        guard let current = batch else { return }
        let job = current.jobs[index]
        batch?.jobs[index].status = .running
        let runID = UUID()
        let reporter = ProgressReporter(jobID: job.id, runID: runID, continuation: progressContinuation)
        let settings = current.settings
        let item = items[job.assetID]
        activeJobs[job.id] = .preparing
        let task = Task {
            let result = await self.process(job, settings: settings, item: item, reporter: reporter)
            await self.jobDidFinish(job.id, runID: runID, result: result)
        }
        running[job.id] = RunningJob(kind: job.kind, runID: runID, task: task)
    }

    private func process(
        _ job: CompressionJob, settings: CompressionSettings, item: MediaItem?, reporter: ProgressReporter
    ) async -> JobResult {
        var job = job
        job.status = .running
        job.failureMessage = nil
        await persist(job)

        var original: LoadedOriginal?
        defer {
            for url in original?.fileURLs ?? [] {
                CompressionWorkspace.removeItem(at: url)
            }
        }
        do {
            let estimate = estimatedResultSize(of: job, item: item, settings: settings)
            let originals = configuration.workspace.appending(path: "Originals", directoryHint: .isDirectory)
            // The loader copies the paired video only for a Live Photo, so the cached trait isn't needed.
            let includesPairedVideo = job.kind == .photo && settings.keepsLivePhotos
            if let local = try await loadLocalOriginal(
                of: job, into: originals, includesPairedVideo: includesPairedVideo)
            {
                original = local
                try reserveSpace(estimate: estimate, download: 0, for: job.id)
            } else {
                try reserveSpace(estimate: estimate, download: job.originalSize, for: job.id)
                original = try await services.loader.loadOriginal(
                    of: job.assetID, into: originals, allowsDownload: true, includesPairedVideo: includesPairedVideo,
                    progress: { reporter.report(.downloading($0)) })
            }
            guard let source = original else { throw LibraryError.loadFailed("Нет копии оригинала") }

            reporter.report(.compressing(0))
            let outcome = try await compress(
                source, kind: job.kind, settings: settings, traits: item?.traits ?? [],
                progress: { reporter.report(.compressing($0)) })
            // The original's copies are no longer needed: free the space before saving to the library.
            for url in source.fileURLs {
                CompressionWorkspace.removeItem(at: url)
            }
            original = nil

            switch outcome {
            case .alreadyOptimal(_, let resultSize):
                job.status = .alreadyOptimal
                job.resultSize = resultSize
            case .compressed(let file):
                defer {
                    for url in file.fileURLs {
                        CompressionWorkspace.removeItem(at: url)
                    }
                }
                reporter.report(.saving)
                let resultID = try await services.writer.save(
                    SaveRequest(
                        fileURL: file.url, pairedVideoURL: file.pairedVideoURL, kind: job.kind,
                        originalAssetID: job.assetID, removesLocation: settings.removesLocation))
                // The file is in the library: no cancellation from here on, otherwise a retry would create a duplicate.
                job.status = .completed
                job.resultSize = file.resultSize
                job.resultAssetID = resultID
                await recordHistory(job, resultID: resultID, resultSize: file.resultSize)
            }
            return .finished(job)
        } catch is CancellationError {
            return .interrupted
        } catch is SpaceShortage {
            return .waitingForSpace
        } catch {
            // A failure caused by cancellation (e.g. a stopped encoder) is an interruption too, not a failure.
            if Task.isCancelled { return .interrupted }
            Logger.queue.error(
                """
                File \(job.assetID, privacy: .private(mask: .hash)) (\(job.kind.rawValue, privacy: .public)) not compressed: \
                \(error.logSummary, privacy: .public)
                """)
            job.status = .failed
            job.failureMessage = CompressionJob.failureMessage(for: error)
            return .finished(job)
        }
    }

    /// `nil` if the original is iCloud-only.
    private func loadLocalOriginal(
        of job: CompressionJob, into directory: URL, includesPairedVideo: Bool
    ) async throws -> LoadedOriginal? {
        do {
            return try await services.loader.loadOriginal(
                of: job.assetID, into: directory, allowsDownload: false, includesPairedVideo: includesPairedVideo,
                progress: { _ in })
        } catch LibraryError.downloadRequired {
            return nil
        }
    }

    private func compress(
        _ original: LoadedOriginal,
        kind: MediaKind,
        settings: CompressionSettings,
        traits: MediaTraits,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome {
        if let pairedVideoURL = original.pairedVideoURL {
            let livePhoto = LivePhotoCompressor(photo: services.photoCompressor, video: services.videoCompressor)
            return try await livePhoto.compress(
                photoURL: original.fileURL, pairedVideoURL: pairedVideoURL, settings: settings, traits: traits,
                progress: progress)
        }
        let compressor = kind == .video ? services.videoCompressor : services.photoCompressor
        return try await compressor.compress(
            CompressionInput(
                fileURL: original.fileURL, settings: settings, traits: traits, timeline: original.timeline),
            progress: progress)
    }

    /// Without metadata, the original size (with a margin).
    private func estimatedResultSize(of job: CompressionJob, item: MediaItem?, settings: CompressionSettings) -> Int64 {
        guard let item,
            let estimate = SavingsEstimator(settings: settings, tuning: configuration.tuning).estimate(for: item)
        else { return job.originalSize }
        return estimate.estimatedSize
    }

    /// Throws `SpaceShortage` if other files are still compressing (this one waits for them), otherwise
    /// `LibraryError.insufficientSpace`.
    private func reserveSpace(estimate: Int64, download: Int64, for jobID: CompressionJob.ID) throws {
        let reservedByOthers = reservations.reduce(0) { $0 + ($1.key == jobID ? 0 : $1.value) }
        do {
            try services.diskSpace.ensureSpace(estimatedResultSize: estimate + reservedByOthers, downloadSize: download)
        } catch {
            if case LibraryError.insufficientSpace = error, running.count > 1 {
                throw SpaceShortage()
            }
            throw error
        }
        reservations[jobID] = estimate + download
    }

    private func recordHistory(_ job: CompressionJob, resultID: String, resultSize: Int64) async {
        do {
            try await history.record(
                CompressionRecord(
                    originalAssetID: job.assetID, resultAssetID: resultID, kind: job.kind,
                    originalSize: job.originalSize, resultSize: resultSize, compressedAt: .now))
        } catch {
            Logger.queue.error("Couldn't write the history: \(error.logSummary, privacy: .public)")
        }
    }

    private func jobDidFinish(_ jobID: CompressionJob.ID, runID: UUID, result: JobResult) async {
        guard running[jobID]?.runID == runID else { return }
        running[jobID] = nil
        activeJobs[jobID] = nil
        reservations[jobID] = nil
        guard let index = batch?.jobs.firstIndex(where: { $0.id == jobID }), var job = batch?.jobs[index] else {
            schedule()
            return
        }
        switch result {
        case .finished(let finished):
            job = finished
            waitsForSpace = false
        case .interrupted:
            job.status = isCancelling ? .cancelled : .pending
            waitsForSpace = false
        case .waitingForSpace:
            job.status = .pending
            // Waiting makes sense only while other files are running; otherwise the next attempt decides.
            waitsForSpace = !running.isEmpty
        }
        batch?.jobs[index] = job
        await persist(job)
        schedule()
        publish()
    }

    private func apply(_ event: ProgressEvent) {
        guard running[event.jobID]?.runID == event.runID else { return }
        activeJobs[event.jobID] = event.activity
        publish()
    }

    private func persist(_ job: CompressionJob) async {
        do {
            try await store.update(job)
        } catch {
            Logger.queue.error("Couldn't save the job: \(error.logSummary, privacy: .public)")
        }
    }

    // MARK: - Subscribers

    private func subscribe(_ id: UUID, _ continuation: AsyncStream<CompressionQueueState>.Continuation) async {
        await prepare()
        subscribers[id] = continuation
        continuation.yield(snapshot)
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    private var snapshot: CompressionQueueState {
        CompressionQueueState(status: status, batch: batch, activeJobs: activeJobs)
    }

    /// Progress is throttled to `publishInterval`; status changes go out immediately.
    private func publish(immediately: Bool = false) {
        if immediately {
            publishNow()
            return
        }
        guard publishTask == nil else { return }
        let interval = configuration.publishInterval
        publishTask = Task {
            try? await Task.sleep(for: interval)
            self.publishTask = nil
            self.publishNow()
        }
    }

    private func publishNow() {
        let state = snapshot
        for (id, continuation) in subscribers {
            if case .terminated = continuation.yield(state) {
                subscribers[id] = nil
            }
        }
        if isActivityStarted, let batch {
            services.activity.update(
                completed: batch.finishedCount, total: batch.jobs.count, fraction: state.fractionCompleted)
        }
    }
}

// MARK: - Supporting types

private struct RunningJob {
    var kind: MediaKind
    /// After a pause the same job is restarted with a new `runID`.
    var runID: UUID
    var task: Task<Void, Never>
}

private enum JobResult: Sendable {
    case finished(CompressionJob)
    /// Paused or cancelled: the file goes back to the queue or is marked as cancelled.
    case interrupted
    case waitingForSpace
}

private struct SpaceShortage: Error { }

struct ProgressEvent: Sendable {
    var jobID: CompressionJob.ID
    var runID: UUID
    var activity: JobActivity
}

/// Called from any thread; steps under 1% aren't reported.
private final class ProgressReporter: Sendable {
    private let jobID: CompressionJob.ID
    private let runID: UUID
    private let continuation: AsyncStream<ProgressEvent>.Continuation
    private let last = OSAllocatedUnfairLock<JobActivity?>(initialState: nil)

    init(jobID: CompressionJob.ID, runID: UUID, continuation: AsyncStream<ProgressEvent>.Continuation) {
        self.jobID = jobID
        self.runID = runID
        self.continuation = continuation
    }

    func report(_ activity: JobActivity) {
        let isNew = last.withLock { last in
            guard Self.isNoticeable(activity, after: last) else { return false }
            last = activity
            return true
        }
        if isNew {
            continuation.yield(ProgressEvent(jobID: jobID, runID: runID, activity: activity))
        }
    }

    private static func isNoticeable(_ activity: JobActivity, after last: JobActivity?) -> Bool {
        switch (last, activity) {
        case (.downloading(let old)?, .downloading(let new)), (.compressing(let old)?, .compressing(let new)):
            abs(new - old) >= 0.01 || (new >= 1 && old < 1)
        default:
            last != activity
        }
    }
}
