import Foundation

public struct CategorySummary: Equatable, Sendable {
    public var category: MediaCategory
    /// Including files excluded by default.
    public var itemCount: Int
    public var totalSize: Int64
    public var selectedCount: Int
    public var selected: SavingsEstimate

    public init(
        category: MediaCategory,
        itemCount: Int = 0,
        totalSize: Int64 = 0,
        selectedCount: Int = 0,
        selected: SavingsEstimate = SavingsEstimate(originalSize: 0, estimatedSize: 0)
    ) {
        self.category = category
        self.itemCount = itemCount
        self.totalSize = totalSize
        self.selectedCount = selectedCount
        self.selected = selected
    }
}

/// Per-category savings and the overview's total, computed from `MediaItem` metadata without PhotoKit. A file in "Large
/// videos" is also in "Videos" but counts once in the total.
public struct LibrarySummary: Equatable, Sendable {
    /// In `MediaCategory.allCases` order, including empty ones.
    public private(set) var categories: [CategorySummary]
    public var selectedCount: Int
    /// Each file is counted once.
    public var selected: SavingsEstimate

    /// - Parameters:
    ///   - estimator: default compression settings (the preset from user settings).
    ///   - exclusions: active exclusion reasons.
    public init(
        items: some Sequence<MediaItem>,
        estimator: SavingsEstimator = SavingsEstimator(),
        exclusions: ExclusionSettings = .default
    ) {
        var byCategory = Dictionary(uniqueKeysWithValues: MediaCategory.allCases.map { ($0, Accumulator()) })
        var total = Accumulator()
        for item in items {
            let categories = item.categories
            guard !categories.isEmpty else { continue }
            let estimate = estimator.estimate(for: item)
            let selectedEstimate = estimate.flatMap { exclusions.isSelectedByDefault(item, estimate: $0) ? $0 : nil }
            for category in categories {
                byCategory[category, default: Accumulator()].add(item, selected: selectedEstimate)
            }
            total.add(item, selected: selectedEstimate)
        }
        categories = MediaCategory.allCases.map { byCategory[$0, default: Accumulator()].summary(for: $0) }
        selectedCount = total.selectedCount
        selected = total.selectedEstimate
    }

    public static let empty = LibrarySummary(items: [])

    public subscript(category: MediaCategory) -> CategorySummary {
        categories.first { $0.category == category } ?? CategorySummary(category: category)
    }
}

private struct Accumulator {
    var itemCount = 0
    var totalSize: Int64 = 0
    var selectedCount = 0
    var selectedOriginalSize: Int64 = 0
    var selectedEstimatedSize: Int64 = 0

    mutating func add(_ item: MediaItem, selected estimate: SavingsEstimate?) {
        itemCount += 1
        totalSize += item.fileSize
        if let estimate {
            selectedCount += 1
            selectedOriginalSize += estimate.originalSize
            selectedEstimatedSize += estimate.estimatedSize
        }
    }

    var selectedEstimate: SavingsEstimate {
        SavingsEstimate(originalSize: selectedOriginalSize, estimatedSize: selectedEstimatedSize)
    }

    func summary(for category: MediaCategory) -> CategorySummary {
        CategorySummary(
            category: category,
            itemCount: itemCount,
            totalSize: totalSize,
            selectedCount: selectedCount,
            selected: selectedEstimate
        )
    }
}
