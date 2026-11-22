import Dependencies
import DependenciesMacros
import Foundation

/// One batch at a time. The batch is persisted: it survives backgrounding, termination and overheating; finished files
/// aren't lost, an interrupted one starts over.
@DependencyClient
public struct CompressionQueueClient: Sendable {
    /// The first subscriber starts the queue: it clears temporary files and finds an interrupted batch
    /// (`.paused(.interrupted)`).
    public var updates: @Sendable () -> AsyncStream<CompressionQueueState> = { .finished }
    /// Files the queue doesn't take (`MediaItem.queueRestriction`) are skipped.
    ///
    /// Throws `CompressionQueueError.batchInProgress` if the previous batch isn't processed yet, and `.tooManyFiles`
    /// above `CompressionRules.maxBatchSize`.
    public var enqueue:
        @Sendable (_ items: [MediaItem], _ settings: CompressionSettings, _ saveMode: SaveMode) async throws ->
            CompressionBatch
    public var resume: @Sendable () async -> Void
    /// Compressed files stay in the library.
    public var cancel: @Sendable () async -> Void
    public var retryFailed: @Sendable () async -> Void
    /// One system confirmation for all originals; declining throws `LibraryError.deletionDeclined`. Already deleted
    /// originals are skipped, so it's safe to call again (e.g. after a retry).
    public var deleteOriginals: @Sendable () async throws -> Void
    public var close: @Sendable () async -> Void
}

extension CompressionQueueClient: TestDependencyKey {
    public static let testValue = CompressionQueueClient()

    /// In-memory queue: a file "compresses" in about a second, every fifth one fails. No batch at launch.
    public static let previewValue = preview()

    public static func preview(interruptedBatch: CompressionBatch? = nil) -> CompressionQueueClient {
        let queue = PreviewCompressionQueue(interruptedBatch: interruptedBatch)
        return CompressionQueueClient(
            updates: { queue.updates() },
            enqueue: { try await queue.enqueue($0, settings: $1, saveMode: $2) },
            resume: { await queue.resume() },
            cancel: { await queue.cancel() },
            retryFailed: { await queue.retryFailed() },
            deleteOriginals: { },
            close: { await queue.close() }
        )
    }
}

extension DependencyValues {
    public var compressionQueue: CompressionQueueClient {
        get { self[CompressionQueueClient.self] }
        set { self[CompressionQueueClient.self] = newValue }
    }
}

private actor PreviewCompressionQueue {
    private var state: CompressionQueueState
    private var subscribers: [UUID: AsyncStream<CompressionQueueState>.Continuation] = [:]
    private var task: Task<Void, Never>?

    init(interruptedBatch: CompressionBatch?) {
        state = interruptedBatch.map { CompressionQueueState(status: .paused(.interrupted), batch: $0) } ?? .idle
    }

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

    func resume() {
        guard state.status == .paused(.interrupted), var batch = state.batch else { return }
        for index in batch.jobs.indices where batch.jobs[index].status == .running {
            batch.jobs[index].status = .pending
        }
        state = CompressionQueueState(status: .running, batch: batch)
        publish()
        run()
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
                    batch.jobs[index].failureMessage = String(localized: "Файла больше нет в галерее", bundle: .module)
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
