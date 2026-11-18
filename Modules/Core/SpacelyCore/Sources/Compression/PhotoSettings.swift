import Foundation

/// The result is always HEIC.
public struct PhotoSettings: Codable, Hashable, Sendable {
    /// 0…1.
    public var quality: Double
    /// `nil` keeps the original size.
    public var maxLongSide: Int?

    public init(quality: Double, maxLongSide: Int?) {
        self.quality = quality
        self.maxLongSide = maxLongSide
    }

    /// Preset values from the spec.
    public init(preset: CompressionPreset) {
        switch preset {
        case .highQuality: self.init(quality: 0.85, maxLongSide: nil)
        case .balanced: self.init(quality: 0.7, maxLongSide: 4032)
        case .maximum: self.init(quality: 0.5, maxLongSide: 2560)
        }
    }
}
