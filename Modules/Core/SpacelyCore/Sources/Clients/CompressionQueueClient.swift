import Dependencies
import DependenciesMacros
import Foundation

/// Очередь сжатия. Живая реализация — `CompressionQueueClient.live(queue:)` в модуле `CompressionQueue`.
///
/// Одна пачка за раз. Пачка хранится на диске: переживает сворачивание, выгрузку из памяти и перегрев;
/// готовые файлы не теряются, прерванный начинается заново.
@DependencyClient
public struct CompressionQueueClient: Sendable {
    /// Текущее состояние и все следующие изменения. Первый подписчик поднимает очередь: она чистит
    /// временные файлы и находит прерванную пачку (`.paused(.interrupted)`).
    public var updates: @Sendable () -> AsyncStream<CompressionQueueState> = { .finished }
    /// Поставить файлы в очередь и начать сжатие. Файлы, которые очередь не берёт
    /// (`MediaItem.queueRestriction`), пропускаются; возвращается созданная пачка.
    ///
    /// Бросает `CompressionQueueError.batchInProgress`, если предыдущая пачка не обработана, и `.tooManyFiles`,
    /// если файлов больше `CompressionRules.maxBatchSize`.
    public var enqueue:
        @Sendable (_ items: [MediaItem], _ settings: CompressionSettings, _ saveMode: SaveMode) async throws ->
            CompressionBatch
    /// Продолжить после паузы.
    public var resume: @Sendable () async -> Void
    /// Отменить оставшиеся файлы; сжатые остаются в галерее.
    public var cancel: @Sendable () async -> Void
    /// Сжать заново файлы с ошибкой.
    public var retryFailed: @Sendable () async -> Void
    /// Удалить оригиналы сжатых файлов пачки одним системным подтверждением.
    ///
    /// Отказ в диалоге — `LibraryError.deletionDeclined`. Уже удалённые оригиналы пропускаются, поэтому
    /// вызывать можно повторно (например, после «Повторить»).
    public var deleteOriginals: @Sendable () async throws -> Void
    /// Убрать завершённую пачку — экран результата закрыт.
    public var close: @Sendable () async -> Void
}

extension CompressionQueueClient: TestDependencyKey {
    public static let testValue = CompressionQueueClient()

    /// Очередь в памяти: файл «сжимается» за ~1 с, каждый пятый — с ошибкой. Без пачки при запуске.
    public static let previewValue: CompressionQueueClient = {
        let queue = PreviewCompressionQueue()
        return CompressionQueueClient(
            updates: { queue.updates() },
            enqueue: { try await queue.enqueue($0, settings: $1, saveMode: $2) },
            resume: { },
            cancel: { await queue.cancel() },
            retryFailed: { await queue.retryFailed() },
            deleteOriginals: { },
            close: { await queue.close() }
        )
    }()
}

extension DependencyValues {
    public var compressionQueue: CompressionQueueClient {
        get { self[CompressionQueueClient.self] }
        set { self[CompressionQueueClient.self] = newValue }
    }
}

/// Фейковая очередь для превью и режима `-SpacelyMock YES`.
private actor PreviewCompressionQueue {
    private var state = CompressionQueueState.idle
    private var subscribers: [UUID: AsyncStream<CompressionQueueState>.Continuation] = [:]
    private var task: Task<Void, Never>?

    nonisolated func updates() -> AsyncStream<CompressionQueueState> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: CompressionQueueState.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { _ in Task { await self.unsubscribe(id) } }
        Task { await self.subscribe(id, continuation) }
        return stream
    }

    func enqueue(_ items: [MediaItem], settings: CompressionSettings, saveMode: SaveMode) throws -> CompressionBatch {
        if let batch = state.batch, !batch.isFinished { throw CompressionQueueError.batchInProgress }
        let accepted = items.filter { $0.queueRestriction(settings: settings) == nil }
        guard !accepted.isEmpty else { throw CompressionQueueError.nothingToCompress }
        guard accepted.count <= CompressionRules.maxBatchSize else { throw CompressionQueueError.tooManyFiles }
        let batch = CompressionBatch(
            id: UUID(), createdAt: .now, settings: settings, saveMode: saveMode,
            jobs: accepted.map { CompressionJob(id: UUID(), assetID: $0.id, kind: $0.kind, originalSize: $0.fileSize) })
        state = CompressionQueueState(status: .running, batch: batch)
        publish()
        run()
        return batch
    }

    func cancel() {
        task?.cancel()
        guard var batch = state.batch else { return }
        for index in batch.jobs.indices where !batch.jobs[index].status.isFinished {
            batch.jobs[index].status = .cancelled
        }
        state = CompressionQueueState(status: .finished, batch: batch)
        publish()
    }

    func retryFailed() {
        guard var batch = state.batch, state.status == .finished else { return }
        for index in batch.jobs.indices where batch.jobs[index].status == .failed {
            batch.jobs[index].status = .pending
            batch.jobs[index].failureMessage = nil
        }
        state = CompressionQueueState(status: .running, batch: batch)
        publish()
        run(failing: false)
    }

    func close() {
        task?.cancel()
        state = .idle
        publish()
    }

    private func run(failing: Bool = true) {
        task = Task {
            var number = 0
            while let index = state.batch?.jobs.firstIndex(where: { $0.status == .pending }) {
                number += 1
                guard var batch = state.batch else { return }
                let job = batch.jobs[index]
                for step in 1...4 {
                    state.activeJobs = [job.id: .compressing(Double(step) / 4)]
                    publish()
                    try? await Task.sleep(for: .milliseconds(250))
                    if Task.isCancelled { return }
                }
                if failing, number.isMultiple(of: 5) {
                    batch.jobs[index].status = .failed
                    batch.jobs[index].failureMessage = "Файла больше нет в галерее"
                } else {
                    batch.jobs[index].status = .completed
                    batch.jobs[index].resultSize = job.originalSize / 4
                    batch.jobs[index].resultAssetID = "\(job.assetID)-compressed"
                }
                state = CompressionQueueState(status: .running, batch: batch)
            }
            state.status = .finished
            publish()
        }
    }

    private func subscribe(_ id: UUID, _ continuation: AsyncStream<CompressionQueueState>.Continuation) {
        subscribers[id] = continuation
        continuation.yield(state)
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    private func publish() {
        for continuation in subscribers.values {
            continuation.yield(state)
        }
    }
}
