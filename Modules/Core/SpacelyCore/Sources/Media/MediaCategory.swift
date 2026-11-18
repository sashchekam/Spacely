import Foundation

/// `rawValue` is a stable identifier used in routes (`spacely://browser/videos`) and storage; don't change it.
public enum MediaCategory: String, CaseIterable, Codable, Hashable, Sendable {
    case videos
    /// Videos larger than 500 MB.
    case largeVideos = "large-videos"
    case raw
    case screenshots
    case photos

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
