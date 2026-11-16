import Foundation

/// Категория медиа на главном экране.
///
/// `rawValue` — стабильный идентификатор для маршрутов (`spacely://browser/videos`) и хранения.
public enum MediaCategory: String, CaseIterable, Codable, Hashable, Sendable {
    case videos
    /// Подкатегория видео: файлы больше 500 МБ.
    case largeVideos = "large-videos"
    case raw
    case screenshots
    case photos

    /// Родительская категория, если это подкатегория.
    public var parent: MediaCategory? {
        switch self {
        case .largeVideos: .videos
        default: nil
        }
    }

    public var title: LocalizedStringResource {
        switch self {
        case .videos: LocalizedStringResource("Видео", bundle: .module)
        case .largeVideos: LocalizedStringResource("Крупные видео", bundle: .module)
        case .raw: LocalizedStringResource("ProRAW и RAW", bundle: .module)
        case .screenshots: LocalizedStringResource("Скриншоты", bundle: .module)
        case .photos: LocalizedStringResource("Фото", bundle: .module)
        }
    }

    /// Имя SF Symbol.
    public var systemImage: String {
        switch self {
        case .videos: "video"
        case .largeVideos: "film.stack"
        case .raw: "camera.aperture"
        case .screenshots: "camera.viewfinder"
        case .photos: "photo"
        }
    }
}
