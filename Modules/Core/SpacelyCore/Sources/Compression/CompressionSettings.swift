import Foundation

/// Stored in the queue as JSON.
public struct CompressionSettings: Codable, Hashable, Sendable {
    public var video: VideoSettings
    public var photo: PhotoSettings
    /// Off: convert to a still photo.
    public var keepsLivePhotos: Bool
    public var removesLocation: Bool

    public init(
        video: VideoSettings,
        photo: PhotoSettings,
        keepsLivePhotos: Bool = true,
        removesLocation: Bool = false
    ) {
        self.video = video
        self.photo = photo
        self.keepsLivePhotos = keepsLivePhotos
        self.removesLocation = removesLocation
    }

    public init(preset: CompressionPreset = .default) {
        self.init(video: VideoSettings(preset: preset), photo: PhotoSettings(preset: preset))
    }

    /// `nil` means custom (changed in Advanced).
    ///
    /// The codec isn't part of a preset: it's a separate choice (HEVC, or H.264 for compatibility) that survives preset
    /// changes and has its own default in settings.
    public var preset: CompressionPreset? {
        CompressionPreset.allCases.first {
            var presetVideo = VideoSettings(preset: $0)
            presetVideo.codec = video.codec
            return video == presetVideo && photo == PhotoSettings(preset: $0)
        }
    }

    /// Replaces the video and photo parameters except the codec.
    public mutating func apply(_ preset: CompressionPreset) {
        let codec = video.codec
        video = VideoSettings(preset: preset)
        video.codec = codec
        photo = PhotoSettings(preset: preset)
    }
}

/// Both modes create a new asset.
///
/// `rawValue` is stored in SwiftData and settings; don't change existing values.
public enum SaveMode: String, CaseIterable, Codable, Hashable, Sendable {
    /// Originals are deleted with one system confirmation at the end of the batch.
    case replace
    /// Originals stay; they can be deleted later on the result screen.
    case copy

    /// Provisional default, see "Open questions" in PLAN.md.
    public static let `default`: Self = .replace

    public var title: LocalizedStringResource {
        switch self {
        case .replace: LocalizedStringResource("Заменить оригиналы", bundle: .module)
        case .copy: LocalizedStringResource("Сохранить копии", bundle: .module)
        }
    }
}
