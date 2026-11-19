import Foundation

extension AnalyticsEvent {
    public static func compressionStarted(_ batch: CompressionBatch) -> Self {
        Self(
            "compression_started",
            [
                .fileCount: batch.jobs.count, .preset: batch.settings.preset?.rawValue ?? "custom",
                .saveMode: batch.saveMode,
            ])
    }

    public static func compressionFinished(jobs: [CompressionJob]) -> Self {
        let completed = jobs.filter { $0.status == .completed }
        return Self(
            "compression_finished",
            [
                .fileCount: jobs.count, .completedCount: completed.count,
                .failedCount: jobs.filter { $0.status == .failed }.count,
                .optimalCount: jobs.filter { $0.status == .alreadyOptimal }.count,
                .cancelledCount: jobs.filter { $0.status == .cancelled }.count,
                .bytesBefore: completed.reduce(Int64.zero) { $0 + $1.originalSize },
                .bytesAfter: completed.reduce(Int64.zero) { $0 + ($1.resultSize ?? 0) },
            ])
    }

    public static func compressionPaused(_ reason: CompressionQueueState.PauseReason) -> Self {
        Self("compression_paused", [.pauseReason: reason.rawValue])
    }

    public static func compressionResumed(_ reason: CompressionQueueState.PauseReason) -> Self {
        Self("compression_resumed", [.pauseReason: reason.rawValue])
    }

    public static func originalsDeleted(count: Int) -> Self {
        Self("originals_deleted", [.fileCount: count])
    }
}
