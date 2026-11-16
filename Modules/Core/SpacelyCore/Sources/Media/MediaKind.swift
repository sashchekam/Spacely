import Foundation

/// Тип файла галереи.
///
/// `rawValue` хранится в SwiftData — не меняй его у существующих значений.
public enum MediaKind: String, CaseIterable, Codable, Hashable, Sendable {
    case photo
    case video
}
