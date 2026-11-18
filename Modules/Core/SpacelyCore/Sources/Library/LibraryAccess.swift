import Foundation

/// `PHAuthorizationStatus` for `.readWrite`.
///
/// `rawValue` is stored in the widget snapshot (`WidgetSnapshot`); don't change it.
public enum LibraryAccess: String, CaseIterable, Codable, Hashable, Sendable {
    case notDetermined
    case full
    /// Only the selected files; the overview shows a "grant full access" banner.
    case limited
    case denied
    /// Blocked by parental controls or a profile; the user can't grant it.
    case restricted

    public var canRead: Bool { self == .full || self == .limited }
}
