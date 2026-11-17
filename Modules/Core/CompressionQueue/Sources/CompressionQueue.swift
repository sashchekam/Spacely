import Foundation
import Persistence
import SpacelyCore
import SwiftData
import os

/// Очередь сжатия: одна пачка за раз, состояние — в SwiftData (`QueueStore`).
///
/// Порядок обработки файла:
/// 1. Копия оригинала без загрузки (`allowsDownload: false`); если он только в iCloud — проверка места
///    с учётом загрузки и повтор с загрузкой.
/// 2. Проверка места: прогноз результата + 500 МБ запаса (+ загрузка). Место резервируется за файлом,
///    пока он в работе; если его не хватает, а другие файлы ещё сжимаются, — файл ждёт их.
/// 3. Сжатие во временный файл, копия оригинала удаляется. Live Photo (с «Сохранять Live Photo») — пара
///    «кадр + видео» (`LivePhotoCompressor`), замедленное видео — композицией «Фото» (`VideoTimeline`).
/// 4. Запись в галерею с метаданными оригинала и запись в историю (`HistoryStore`) — по ней сканер
///    сразу помечает результат «Уже сжато». После записи файл не отменяется: он уже в галерее.
///
/// Видео сжимаются по одному (аппаратный кодек не ускоряется от параллелизма), фото — до 4 одновременно.
/// Ошибка одного файла не останавливает очередь. При перегреве и по окончании времени в фоне файлы
/// в работе отменяются и начнутся заново; готовые сохранены. После выгрузки из памяти пачка ждёт
/// «Продолжить» (`.paused(.interrupted)`).
public actor CompressionQueue {
    /// Чем очередь работает с файлами и системой. Живые реализации подставляет `App`, в тестах — фейки.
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
        /// Временная папка: копии оригиналов (`Originals/`) и результаты компрессоров. Очищается при запуске.
        public var workspace: URL
        /// Сколько видео одновременно.
        public var maxConcurrentVideos: Int
        /// Сколько фото одновременно.
        public var maxConcurrentPhotos: Int
        /// Коэффициенты прогноза — для проверки места.
        public var tuning: CompressionTuning
        /// Как часто публиковать прогресс: состояние с большой пачкой не рассылается на каждый процент.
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
    private let configuration: Configuration
    private let logger = Logger(subsystem: "Spacely", category: "CompressionQueue")
    private let progressEvents: AsyncStream<ProgressEvent>
    private let progressContinuation: AsyncStream<ProgressEvent>.Continuation

    private var preparation: Task<Void, Never>?
    private var monitors: [Task<Void, Never>] = []
    private var status: CompressionQueueState.Status = .idle
    private var batch: CompressionBatch?
    /// Метаданные файлов пачки — для прогноза (проверка места) и признаков (скриншот).
    private var items: [String: MediaItem] = [:]
    private var activeJobs: [CompressionJob.ID: JobActivity] = [:]
    private var running: [CompressionJob.ID: RunningJob] = [:]
    /// Место, занятое файлами в работе: прогноз результата + загрузка из iCloud.
    private var reservations: [CompressionJob.ID: Int64] = [:]
    /// Файлу не хватило места, пока сжимались другие: новые не запускаются, пока кто-то не закончит.
    private var waitsForSpace = false
    private var isCancelling = false
    private var isActivityStarted = false
    private var subscribers: [UUID: AsyncStream<CompressionQueueState>.Continuation] = [:]
    private var publishTask: Task<Void, Never>?

    /// - Parameter history: тот же экземпляр, что у сканера: по его сигналу сканер помечает результат «Уже сжато».
    public init(
        modelContainer: ModelContainer,
        history: HistoryStore,
        services: Services,
        configuration: Configuration = Configuration()
    ) {
        store = QueueStore(modelContainer: modelContainer)
        cache = ScanCacheStore(modelContainer: modelContainer)
        self.history = history
        self.services = services
        self.configuration = configuration
        (progressEvents, progressContinuation) = AsyncStream.makeStream(of: ProgressEvent.self)
    }

    deinit {
        for monitor in monitors {
            monitor.cancel()
        }
        progressContinuation.finish()
    }

    // MARK: - Интерфейс

    /// Текущее состояние и все следующие. Подписчику важно только последнее, промежуточные отбрасываются.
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

    /// Поставить файлы в очередь и начать сжатие. Повторы и файлы, которые очередь не берёт
    /// (`MediaItem.queueRestriction`), пропускаются.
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
        // Пачка занимает очередь сразу: повторная постановка во время записи получит `batchInProgress`.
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
        self.items = Dictionary(accepted.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        logger.info("Новая пачка: \(accepted.count) из \(items.count) файлов")
        run()
        return newBatch
    }

    /// Продолжить после паузы. Если устройство всё ещё перегрето — пауза остаётся.
    public func resume() async {
        await prepare()
        guard case .paused = status else { return }
        run()
    }

    /// Отменить оставшиеся файлы. Файлы в работе прерываются (кроме уже записанных в галерею),
    /// сжатые остаются; пачка завершается.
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
        for job in running.values {
            job.task.cancel()
        }
        checkCompletion()
        publish(immediately: true)
        for job in cancelled {
            await persist(job)
        }
    }

    /// Сжать заново файлы с ошибкой (после завершения пачки).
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
        batch = current
        for job in retried {
            await persist(job)
        }
        run()
    }

    /// Удалить оригиналы сжатых файлов пачки одним системным подтверждением.
    ///
    /// Отказ — `LibraryError.deletionDeclined`. Уже удалённые оригиналы пропускает `MediaLibraryWriter`.
    public func deleteOriginals() async throws {
        await prepare()
        guard let batch else { return }
        guard batch.isFinished else { throw CompressionQueueError.batchInProgress }
        let ids = batch.completedJobs.map(\.assetID)
        guard !ids.isEmpty else { return }
        try await services.writer.deleteAssets(withIDs: ids)
        do {
            try await history.markOriginalsDeleted(originalAssetIDs: ids)
        } catch {
            logger.error("Не удалось отметить удалённые оригиналы: \(String(describing: error), privacy: .public)")
        }
        logger.info("Удалено оригиналов: \(ids.count)")
    }

    /// Убрать завершённую пачку (экран результата закрыт).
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
            logger.error("Не удалось удалить пачку: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Запуск

    /// Первое обращение: очистка временной папки, прерванная пачка, наблюдение за перегревом и фоном.
    private func prepare() async {
        if preparation == nil {
            preparation = Task { await load() }
        }
        await preparation?.value
    }

    private func load() async {
        // Недописанные файлы прошлого запуска: ни один файл ещё не в работе.
        try? FileManager.default.removeItem(at: configuration.workspace)
        startMonitoring()
        do {
            guard var stored = try await store.latestBatch() else { return }
            if !stored.isFinished {
                try await store.resetInterruptedJobs(batchID: stored.id)
                stored = try await store.batch(id: stored.id) ?? stored
                stored = await recoverSavedJobs(in: stored)
            }
            batch = stored
            status = stored.isFinished ? .finished : .paused(.interrupted)
            let cached = try await cache.items(ids: stored.jobs.map(\.assetID))
            items = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            logger.info(
                "Пачка с прошлого запуска: готово \(stored.finishedCount) из \(stored.jobs.count)")
        } catch {
            logger.error("Не удалось прочитать очередь: \(String(describing: error), privacy: .public)")
        }
    }

    /// Файл записан в галерею, а статус задачи не сохранился (приложение выгрузили в этот момент):
    /// по истории задача считается готовой, иначе повтор создал бы дубль.
    private func recoverSavedJobs(in batch: CompressionBatch) async -> CompressionBatch {
        var batch = batch
        let unfinished = batch.jobs.filter { !$0.status.isFinished }.map(\.assetID)
        let records: [CompressionRecord]
        do {
            records = try await history.records(originalAssetIDs: unfinished, since: batch.createdAt)
        } catch {
            logger.error("Не удалось прочитать историю: \(String(describing: error), privacy: .public)")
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

    // MARK: - Состояние очереди

    /// Начать или продолжить пачку.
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

    /// Пауза: файлы в работе отменяются и вернутся в очередь.
    private func pause(_ reason: CompressionQueueState.PauseReason) {
        guard status == .running else { return }
        logger.notice("Пауза: \(String(describing: reason), privacy: .public)")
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

    /// Запустить файлы, для которых есть место в лимитах; завершить пачку, если всё обработано.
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
        status = .finished
        isCancelling = false
        updateActivity()
        publish(immediately: true)
        let completed = batch.completedJobs.count
        let optimal = batch.jobs.filter { $0.status == .alreadyOptimal }.count
        let failed = batch.failedJobs.count
        let saved = batch.savedBytes.formatted(.byteCount(style: .file))
        logger.info(
            "Пачка завершена: сжато \(completed), уже оптимальны \(optimal), ошибок \(failed), экономия \(saved, privacy: .public)"
        )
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

    // MARK: - Файл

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
            // Парное видео загрузчик скопирует, только если это Live Photo, — признак из кэша не нужен.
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
            // Копии оригинала больше не нужны — место освобождается до записи в галерею.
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
                // Файл уже в галерее: дальше — без отмены, иначе повтор создал бы дубль.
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
            // Ошибка из-за отмены (например, кодировщик остановлен) — тоже прерывание, а не неудача.
            if Task.isCancelled { return .interrupted }
            logger.error(
                "Файл не сжат (\(job.kind.rawValue, privacy: .public)): \(String(describing: error), privacy: .public)")
            job.status = .failed
            job.failureMessage = CompressionJob.failureMessage(for: error)
            return .finished(job)
        }
    }

    /// Копия оригинала без загрузки; `nil` — оригинал только в iCloud.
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

    /// Сжать копию оригинала: Live Photo — парой, остальное — компрессором по типу.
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

    /// Прогноз размера результата; без метаданных — размер оригинала (с запасом).
    private func estimatedResultSize(of job: CompressionJob, item: MediaItem?, settings: CompressionSettings) -> Int64 {
        guard let item,
            let estimate = SavingsEstimator(settings: settings, tuning: configuration.tuning).estimate(for: item)
        else { return job.originalSize }
        return estimate.estimatedSize
    }

    /// Зарезервировать место под файл с учётом файлов в работе.
    ///
    /// Если места нет, а другие файлы ещё сжимаются, — `SpaceShortage`: файл подождёт, пока они закончат.
    /// Если других нет — `LibraryError.insufficientSpace`.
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
            logger.error("Не удалось записать историю: \(String(describing: error), privacy: .public)")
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
            // Ждать есть кого, только если другие файлы ещё в работе; иначе следующая попытка решит сама.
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
            logger.error("Не удалось сохранить задачу: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Подписчики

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

    /// Разослать состояние. Прогресс копится и уходит не чаще `publishInterval`; смена статуса — сразу.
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

// MARK: - Вспомогательные типы

private struct RunningJob {
    var kind: MediaKind
    /// Запуск задачи: после паузы та же задача запускается заново с новым `runID`.
    var runID: UUID
    var task: Task<Void, Never>
}

private enum JobResult: Sendable {
    case finished(CompressionJob)
    /// Отменено (пауза или «Отменить»): файл вернётся в очередь или будет отмечен отменённым.
    case interrupted
    /// Места не хватило, пока сжимались другие файлы.
    case waitingForSpace
}

private struct SpaceShortage: Error { }

struct ProgressEvent: Sendable {
    var jobID: CompressionJob.ID
    var runID: UUID
    var activity: JobActivity
}

/// Прогресс из колбэков загрузчика и компрессора (с любого потока): шаги меньше 1% не отправляются.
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
