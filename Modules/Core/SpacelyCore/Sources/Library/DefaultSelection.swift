import Foundation

extension Sequence where Element == MediaItem {
    /// Category files selected by default (no active exclusions) that the queue will compress with these settings
    /// (`MediaItem.queueRestriction`). Largest first, so the savings are visible right away.
    public func defaultSelection(
        in category: MediaCategory,
        settings: CompressionSettings = CompressionSettings(),
        exclusions: ExclusionSettings = .default,
        tuning: CompressionTuning = .default
    ) -> [MediaItem] {
        let estimator = SavingsEstimator(settings: settings, tuning: tuning)
        return filter { item in
            guard item.belongs(to: category), item.queueRestriction(settings: settings) == nil,
                let estimate = estimator.estimate(for: item)
            else { return false }
            return exclusions.isSelectedByDefault(item, estimate: estimate)
        }
        .sorted { $0.fileSize > $1.fileSize }
    }
}
