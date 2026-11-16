import Foundation

/// Пресет сжатия — один на видео и фото (значения — в `VideoSettings(preset:)` и `PhotoSettings(preset:)`).
///
/// `rawValue` хранится в настройках пользователя — не меняй его у существующих значений.
public enum CompressionPreset: String, CaseIterable, Codable, Hashable, Sendable {
    case highQuality = "high-quality"
    case balanced
    case maximum

    public static let `default`: Self = .balanced

    public var title: LocalizedStringResource {
        switch self {
        case .highQuality: LocalizedStringResource("Высокое качество", bundle: .module)
        case .balanced: LocalizedStringResource("Сбалансированно", bundle: .module)
        case .maximum: LocalizedStringResource("Максимальное сжатие", bundle: .module)
        }
    }
}
