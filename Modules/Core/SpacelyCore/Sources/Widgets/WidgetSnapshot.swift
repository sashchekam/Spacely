import Foundation

/// Что виджеты знают о галерее: суммы обзора на момент последнего расчёта.
///
/// Виджет сам галерею не сканирует — приложение передаёт снимок через `WidgetSnapshotClient`, тот кладёт его
/// в общий контейнер App Group (`WidgetSnapshotStore` в модуле `WidgetData`). Хранится JSON-ом, а приложение
/// и виджет обновляются вместе — но новый виджет может прочитать снимок старой версии, поэтому новые поля
/// добавляй только необязательными.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// Доступ к галерее: без него сумм нет, виджет предлагает открыть приложение.
    public var access: LibraryAccess
    /// «Можно освободить ≈ X» — прогноз по файлам, которые выбираются по умолчанию (как на обзоре).
    public var freeableBytes: Int64
    /// То же по категориям, в порядке `MediaCategory.allCases`.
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

    /// Суммы обзора: итог и категории считает `LibrarySummary` с настройками пользователя.
    public init(access: LibraryAccess, summary: LibrarySummary) {
        self.init(
            access: access,
            freeableBytes: summary.selected.savedBytes,
            categories: summary.categories.map {
                Category(category: $0.category, freeableBytes: $0.selected.savedBytes)
            }
        )
    }

    /// Можно освободить в категории; 0 — если её нет в снимке.
    public func freeableBytes(in category: MediaCategory) -> Int64 {
        categories.first { $0.category == category }?.freeableBytes ?? 0
    }
}

extension WidgetSnapshot {
    /// Как на макетах обзора: ≈ 8,4 ГБ. Галерея виджетов и `previewValue`.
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
