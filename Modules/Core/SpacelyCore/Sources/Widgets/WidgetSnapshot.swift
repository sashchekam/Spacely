import Foundation

/// The overview totals as of the last computation.
///
/// Widgets don't scan the library: the app sends the snapshot via `WidgetSnapshotClient`, which stores it in the App
/// Group container (`WidgetSnapshotStore` in `WidgetData`). It's JSON, and while the app and the widget update
/// together, a new widget may still read an old snapshot, so add new fields only as optional.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// Without it there are no totals and the widget offers to open the app.
    public var access: LibraryAccess
    /// Estimate for files selected by default, as on the overview.
    public var freeableBytes: Int64
    /// In `MediaCategory.allCases` order.
    public var categories: [Category]

    public struct Category: Codable, Equatable, Sendable {
        public var category: MediaCategory
        public var freeableBytes: Int64

        public init(category: MediaCategory, freeableBytes: Int64) {
            self.category = category
            self.freeableBytes = max(0, freeableBytes)
        }
    }

    public init(access: LibraryAccess, freeableBytes: Int64 = 0, categories: [Category] = []) {
        self.access = access
        self.freeableBytes = max(0, freeableBytes)
        self.categories = categories
    }

    public init(access: LibraryAccess, summary: LibrarySummary) {
        self.init(
            access: access,
            freeableBytes: summary.selected.savedBytes,
            categories: summary.categories.map {
                Category(category: $0.category, freeableBytes: $0.selected.savedBytes)
            }
        )
    }

    /// 0 if the category isn't in the snapshot.
    public func freeableBytes(in category: MediaCategory) -> Int64 {
        categories.first { $0.category == category }?.freeableBytes ?? 0
    }
}

extension WidgetSnapshot {
    /// Matches the overview designs: ≈ 8.4 GB. Used in the widget gallery and `previewValue`.
    public static let preview = WidgetSnapshot(
        access: .full,
        freeableBytes: 8_400_000_000,
        categories: [
            Category(category: .videos, freeableBytes: 6_100_000_000),
            Category(category: .largeVideos, freeableBytes: 3_200_000_000),
            Category(category: .raw, freeableBytes: 900_000_000),
            Category(category: .screenshots, freeableBytes: 600_000_000),
            Category(category: .photos, freeableBytes: 800_000_000),
        ]
    )
}
