extension AnalyticsEvent {
    public static func comparisonPreviewReady(_ kind: MediaKind) -> Self {
        Self("comparison_preview_ready", [.mediaKind: kind])
    }

    public static func comparisonPreviewFailed(_ kind: MediaKind, error: any Error) -> Self {
        Self("comparison_preview_failed", [.mediaKind: kind, .error: error.analyticsSummary])
    }
}
