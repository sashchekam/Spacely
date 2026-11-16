import Foundation

/// Параметры сжатия фото. Результат всегда в HEIC.
public struct PhotoSettings: Codable, Hashable, Sendable {
    /// Качество HEIC, 0…1.
    public var quality: Double
    /// Ограничение длинной стороны в пикселях; `nil` — исходная.
    public var maxLongSide: Int?

    public init(quality: Double, maxLongSide: Int?) {
        self.quality = quality
        self.maxLongSide = maxLongSide
    }

    /// Значения пресетов из спецификации (стартовые, уточняются калибровкой на этапе 3).
    public init(preset: CompressionPreset) {
        switch preset {
        case .highQuality: self.init(quality: 0.85, maxLongSide: nil)
        case .balanced: self.init(quality: 0.7, maxLongSide: 4032)
        case .maximum: self.init(quality: 0.5, maxLongSide: 2560)
        }
    }
}
