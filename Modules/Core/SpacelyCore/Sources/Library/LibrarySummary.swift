import Foundation

/// Сводка по одной категории — карточка на обзоре.
public struct CategorySummary: Equatable, Sendable {
    public var category: MediaCategory
    /// Все файлы категории, включая исключённые по умолчанию.
    public var itemCount: Int
    public var totalSize: Int64
    /// Файлы, которые выбираются по умолчанию (без исключений).
    public var selectedCount: Int
    /// Прогноз сжатия выбранных по умолчанию файлов: «≈ X» на карточке — `selected.savedBytes`.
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

/// Суммы экономии по категориям и «Можно освободить ≈ X» для обзора.
///
/// Считается по метаданным (`MediaItem`) без PhotoKit. Файл из «Крупных видео» входит и в «Видео»,
/// но в общий итог попадает один раз.
public struct LibrarySummary: Equatable, Sendable {
    /// Все категории в порядке `MediaCategory.allCases`, включая пустые.
    public private(set) var categories: [CategorySummary]
    /// Сколько файлов выбирается по умолчанию во всех категориях.
    public var selectedCount: Int
    /// «Можно освободить ≈ X» — `selected.savedBytes`; каждый файл учтён один раз.
    public var selected: SavingsEstimate

    /// - Parameters:
    ///   - estimator: настройки сжатия по умолчанию (пресет из настроек пользователя).
    ///   - exclusions: какие причины исключения действуют.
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
