import Foundation
import SpacelyCore
import SwiftData

/// Очередь сжатия на диске: переживает сворачивание, выгрузку из памяти и перезапуск.
public actor QueueStore: ModelActor {
    public nonisolated let modelContainer: ModelContainer
    public nonisolated let modelExecutor: any ModelExecutor

    public init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
    }

    /// Сохраняет пачку целиком; существующая пачка с тем же `id` заменяется.
    public func save(_ batch: CompressionBatch) throws {
        try deleteRecords(batchID: batch.id)
        modelContext.insert(
            QueuedBatch(
                batchID: batch.id,
                createdAt: batch.createdAt,
                settingsData: try JSONEncoder().encode(batch.settings),
                saveModeRaw: batch.saveMode.rawValue
            ))
        for (order, job) in batch.jobs.enumerated() {
            let record = QueuedJob(jobID: job.id, batchID: batch.id, order: order)
            record.update(from: job)
            modelContext.insert(record)
        }
        try modelContext.save()
    }

    public func batch(id: UUID) throws -> CompressionBatch? {
        let descriptor = FetchDescriptor<QueuedBatch>(predicate: #Predicate { $0.batchID == id })
        return try modelContext.fetch(descriptor).first.map(makeBatch)
    }

    /// Последняя пачка, завершённая или нет. Очередь хранит одну пачку: завершённая остаётся до закрытия
    /// экрана результата — после перезапуска из неё можно удалить оригиналы.
    public func latestBatch() throws -> CompressionBatch? {
        var descriptor = FetchDescriptor<QueuedBatch>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first.map(makeBatch)
    }

    /// Последняя незавершённая пачка — для баннера «Сжатие прервано: готово N из M».
    public func unfinishedBatch() throws -> CompressionBatch? {
        let unfinished = CompressionJob.Status.allCases.filter { !$0.isFinished }.map(\.rawValue)
        let jobs = try modelContext.fetch(
            FetchDescriptor<QueuedJob>(predicate: #Predicate { unfinished.contains($0.statusRaw) }))
        let batchIDs = Array(Set(jobs.map(\.batchID)))
        guard !batchIDs.isEmpty else { return nil }
        var descriptor = FetchDescriptor<QueuedBatch>(
            predicate: #Predicate { batchIDs.contains($0.batchID) },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first.map(makeBatch)
    }

    /// Обновляет статус и результат задачи.
    public func update(_ job: CompressionJob) throws {
        let id = job.id
        guard
            let record = try modelContext.fetch(FetchDescriptor<QueuedJob>(predicate: #Predicate { $0.jobID == id }))
                .first
        else { throw QueueStoreError.jobNotFound(id) }
        record.update(from: job)
        try modelContext.save()
    }

    /// После прерывания задачи, которые сжимались, начинаются заново.
    public func resetInterruptedJobs(batchID: UUID) throws {
        let running = CompressionJob.Status.running.rawValue
        let records = try modelContext.fetch(
            FetchDescriptor<QueuedJob>(predicate: #Predicate { $0.batchID == batchID && $0.statusRaw == running }))
        for record in records {
            record.statusRaw = CompressionJob.Status.pending.rawValue
        }
        try modelContext.save()
    }

    public func deleteBatch(id: UUID) throws {
        try deleteRecords(batchID: id)
        try modelContext.save()
    }

    private func deleteRecords(batchID: UUID) throws {
        try modelContext.delete(model: QueuedJob.self, where: #Predicate { $0.batchID == batchID })
        try modelContext.delete(model: QueuedBatch.self, where: #Predicate { $0.batchID == batchID })
    }

    private func makeBatch(_ record: QueuedBatch) throws -> CompressionBatch {
        let batchID = record.batchID
        let jobs = try modelContext.fetch(
            FetchDescriptor<QueuedJob>(
                predicate: #Predicate { $0.batchID == batchID }, sortBy: [SortDescriptor(\.order)])
        )
        return CompressionBatch(
            id: batchID,
            createdAt: record.createdAt,
            settings: try JSONDecoder().decode(CompressionSettings.self, from: record.settingsData),
            saveMode: SaveMode(rawValue: record.saveModeRaw) ?? .default,
            jobs: try jobs.map { try $0.job() }
        )
    }
}

public enum QueueStoreError: Error, Equatable {
    case jobNotFound(UUID)
    /// Запись создана будущей версией приложения и не читается.
    case unknownValue(String)
}

extension QueuedJob {
    func update(from job: CompressionJob) {
        assetID = job.assetID
        kindRaw = job.kind.rawValue
        statusRaw = job.status.rawValue
        originalSize = job.originalSize
        resultSize = job.resultSize
        resultAssetID = job.resultAssetID
        failureMessage = job.failureMessage
    }

    func job() throws -> CompressionJob {
        guard let kind = MediaKind(rawValue: kindRaw) else { throw QueueStoreError.unknownValue(kindRaw) }
        guard let status = CompressionJob.Status(rawValue: statusRaw) else {
            throw QueueStoreError.unknownValue(statusRaw)
        }
        return CompressionJob(
            id: jobID,
            assetID: assetID,
            kind: kind,
            status: status,
            originalSize: originalSize,
            resultSize: resultSize,
            resultAssetID: resultAssetID,
            failureMessage: failureMessage
        )
    }
}
