import Foundation

public struct CompressionQueueState: Equatable, Sendable {
    public enum Status: Hashable, Sendable {
        case idle
        case running
        /// Finished files are saved, running ones restart.
        case paused(PauseReason)
        /// The batch stays until `close` for the result screen and deleting originals.
        case finished
    }

    public enum PauseReason: String, Hashable, Sendable {
        /// The previous launch was interrupted (termination, relaunch). The user resumes it.
        case interrupted
        /// `thermalState` `.serious` / `.critical`. Resumes by itself after cooling down.
        case overheated
        /// iOS 17–25: ~30 s; iOS 26: the system stopped the task. Resumes by itself when the app is opened again.
        case backgroundTimeExpired = "background_time_expired"
    }

    public var status: Status
    /// `nil` when the queue is empty.
    public var batch: CompressionBatch?
    public var activeJobs: [CompressionJob.ID: JobActivity]

    public init(
        status: Status = .idle, batch: CompressionBatch? = nil, activeJobs: [CompressionJob.ID: JobActivity] = [:]
    ) {
        self.status = status
        self.batch = batch
        self.activeJobs = activeJobs
    }

    public static let idle = CompressionQueueState()

    /// By file size, 0…1: finished files count fully, running ones by their compression progress.
    public var fractionCompleted: Double {
        guard let batch else { return 0 }
        let total = batch.jobs.reduce(0.0) { $0 + Double(max(1, $1.originalSize)) }
        guard total > 0 else { return 1 }
        let done = batch.jobs.reduce(0.0) { sum, job in
            let weight = Double(max(1, job.originalSize))
            if job.status.isFinished { return sum + weight }
            return sum + weight * (activeJobs[job.id]?.fractionOfJob ?? 0)
        }
        return min(1, done / total)
    }
}

public enum JobActivity: Hashable, Sendable {
    /// Copying the original into the temporary directory.
    case preparing
    /// iCloud download, 0…1.
    case downloading(Double)
    /// 0…1.
    case compressing(Double)
    case saving

    /// Only compression counts: it takes almost all the time.
    var fractionOfJob: Double {
        switch self {
        case .preparing, .downloading: 0
        case .compressing(let fraction): min(1, max(0, fraction))
        case .saving: 1
        }
    }
}

extension CompressionBatch {
    /// Excluding already optimal ones.
    public var completedJobs: [CompressionJob] { jobs.filter { $0.status == .completed } }

    public var failedJobs: [CompressionJob] { jobs.filter { $0.status == .failed } }

    /// After the originals of compressed files are deleted.
    public var savedBytes: Int64 {
        completedJobs.reduce(0) { $0 + max(0, $1.originalSize - ($1.resultSize ?? $1.originalSize)) }
    }
}

public enum CompressionQueueError: Error, Hashable, Sendable {
    /// It has to be resumed or cancelled first.
    case batchInProgress
    /// None of the files can be compressed by the queue (`MediaItem.queueRestriction`).
    case nothingToCompress
    case tooManyFiles
}
