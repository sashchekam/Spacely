import Foundation

/// One preset for both video and photo (values in `VideoSettings(preset:)` and `PhotoSettings(preset:)`).
///
/// `rawValue` is stored in user settings; don't change existing values.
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
