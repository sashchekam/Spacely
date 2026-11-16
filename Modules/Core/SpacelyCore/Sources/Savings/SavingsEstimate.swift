import Foundation

/// Прогноз сжатия одного файла. В интерфейсе всегда показывается со знаком «≈».
public struct SavingsEstimate: Hashable, Codable, Sendable {
    public var originalSize: Int64
    /// Ожидаемый размер результата; не больше оригинала.
    public var estimatedSize: Int64

    public init(originalSize: Int64, estimatedSize: Int64) {
        self.originalSize = max(0, originalSize)
        self.estimatedSize = min(max(0, estimatedSize), self.originalSize)
    }

    public var savedBytes: Int64 { originalSize - estimatedSize }

    /// Доля экономии, 0…1.
    public var savedFraction: Double {
        originalSize > 0 ? Double(savedBytes) / Double(originalSize) : 0
    }

    /// `false` — метка «Не стоит сжимать» (экономия меньше 20%).
    public var isWorthCompressing: Bool {
        savedFraction >= CompressionRules.minimumWorthwhileSavings
    }
}

/// Считает прогноз экономии по метаданным файла — без PhotoKit и без чтения самих файлов.
///
/// Видео: целевой битрейт × длительность. Фото: доля размера оригинала по формату с поправками
/// на качество и разрешение результата.
public struct SavingsEstimator: Hashable, Sendable {
    public var settings: CompressionSettings
    public var tuning: CompressionTuning

    public init(settings: CompressionSettings = CompressionSettings(), tuning: CompressionTuning = .default) {
        self.settings = settings
        self.tuning = tuning
    }

    /// `nil` — файл не сжимается (GIF, нет длительности или размера кадра).
    public func estimate(for item: MediaItem) -> SavingsEstimate? {
        guard item.fileSize > 0 else { return nil }
        let estimatedSize: Int64
        switch item.kind {
        case .video:
            guard let target = settings.video.target(for: VideoSource(item), tuning: tuning) else { return nil }
            estimatedSize = target.estimatedFileSize
        case .photo:
            let source = PhotoSource(item)
            guard let target = settings.photo.target(for: source) else { return nil }
            estimatedSize = target.estimatedFileSize(from: source, tuning: tuning)
        }
        return SavingsEstimate(originalSize: item.fileSize, estimatedSize: estimatedSize)
    }
}
