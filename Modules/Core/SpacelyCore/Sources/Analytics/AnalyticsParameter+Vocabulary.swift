import Foundation

/// The shared vocabulary: an event reuses these names instead of inventing its own, so a name registered once as a
/// custom dimension or metric reports on every event that carries it. A name keeps its meaning and units for good:
/// reports mix data from every installed version.
extension AnalyticsParameter {
    public static let screenName = Self("screen_name")
    public static let pauseReason = Self("pause_reason")
    public static let source = Self("source")
    public static let libraryAccess = Self("library_access")
    /// `MediaCategory`.
    public static let category = Self("category")
    /// `MediaKind`.
    public static let mediaKind = Self("media_kind")
    /// `CompressionPreset`.
    public static let preset = Self("preset")
    /// `SaveMode`.
    public static let saveMode = Self("save_mode")
    /// `VideoCodec`.
    public static let videoCodec = Self("video_codec")
    public static let fileCount = Self("file_count")
    public static let completedCount = Self("completed_count")
    public static let optimalCount = Self("optimal_count")
    public static let cancelledCount = Self("cancelled_count")
    public static let failedCount = Self("failed_count")
    /// Bytes: before compression, after it and their difference.
    public static let bytesBefore = Self("bytes_before")
    public static let bytesAfter = Self("bytes_after")
    public static let bytesSaved = Self("bytes_saved")
    /// Seconds, to a tenth (`Duration`).
    public static let durationSeconds = Self("duration_s")
    /// `Error.logSummary`, cut to 100 characters: the type and case or the domain and code, never the description.
    public static let error = Self("error")
}

extension Error {
    /// For the `error` parameter: `logSummary` within Firebase's 100 characters.
    public var analyticsSummary: String {
        String(logSummary.prefix(100))
    }
}
