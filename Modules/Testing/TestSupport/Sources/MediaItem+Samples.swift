import Foundation
import SpacelyCore

/// Типичные файлы iPhone для тестов расчётов.
extension MediaItem {
    /// Видео; по умолчанию — минута 4K60 с iPhone (≈400 МБ).
    public static func sampleVideo(
        id: String = "video-\(UUID().uuidString)",
        width: Int = 3840,
        height: Int = 2160,
        duration: TimeInterval = 60,
        fileSize: Int64 = 400_000_000,
        traits: MediaTraits = []
    ) -> MediaItem {
        MediaItem(
            id: id, kind: .video, pixelWidth: width, pixelHeight: height, duration: duration,
            fileSize: fileSize, creationDate: Date(timeIntervalSince1970: 1_700_000_000), traits: traits)
    }

    /// Фото; по умолчанию — HEIC 12 Мп с iPhone (≈2,5 МБ).
    public static func samplePhoto(
        id: String = "photo-\(UUID().uuidString)",
        format: PhotoFormat = .heic,
        width: Int = 4032,
        height: Int = 3024,
        fileSize: Int64 = 2_500_000,
        traits: MediaTraits = []
    ) -> MediaItem {
        MediaItem(
            id: id, kind: .photo, photoFormat: format, pixelWidth: width, pixelHeight: height,
            fileSize: fileSize, creationDate: Date(timeIntervalSince1970: 1_700_000_000), traits: traits)
    }

    /// Live Photo: HEIC 12 Мп (≈2,5 МБ) и парное видео (≈3 МБ).
    public static func sampleLivePhoto(
        id: String = "live-\(UUID().uuidString)",
        photoSize: Int64 = 2_500_000,
        pairedVideoSize: Int64 = 3_000_000
    ) -> MediaItem {
        MediaItem(
            id: id, kind: .photo, photoFormat: .heic, pixelWidth: 4032, pixelHeight: 3024,
            fileSize: photoSize + pairedVideoSize, pairedVideoSize: pairedVideoSize,
            creationDate: Date(timeIntervalSince1970: 1_700_000_000), traits: .livePhoto)
    }

    /// PNG-скриншот iPhone 15 Pro (1179 × 2556, ≈2 МБ).
    public static func sampleScreenshot(id: String = "screenshot-\(UUID().uuidString)") -> MediaItem {
        samplePhoto(id: id, format: .png, width: 1179, height: 2556, fileSize: 2_000_000, traits: .screenshot)
    }

    /// ProRAW 48 Мп (≈75 МБ).
    public static func sampleProRAW(id: String = "raw-\(UUID().uuidString)") -> MediaItem {
        samplePhoto(id: id, format: .raw, width: 8064, height: 6048, fileSize: 75_000_000)
    }
}
