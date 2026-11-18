import Foundation

/// `rawValue` is stored in SwiftData; don't change existing values.
public enum MediaKind: String, CaseIterable, Codable, Hashable, Sendable {
    case photo
    case video
}
