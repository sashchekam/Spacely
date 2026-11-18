import Foundation
import SpacelyCore

extension MediaItem {
    /// A minute of iPhone 4K60 (≈400 MB) by default.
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

    /// A 12 MP iPhone HEIC (≈2.5 MB) by default.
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

    /// 12 MP HEIC (≈2.5 MB) with a paired video (≈3 MB).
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

    /// iPhone 15 Pro PNG screenshot (1179 × 2556, ≈2 MB).
    public static func sampleScreenshot(id: String = "screenshot-\(UUID().uuidString)") -> MediaItem {
        samplePhoto(id: id, format: .png, width: 1179, height: 2556, fileSize: 2_000_000, traits: .screenshot)
    }

    /// ≈75 MB.
    public static func sampleProRAW(id: String = "raw-\(UUID().uuidString)") -> MediaItem {
        samplePhoto(id: id, format: .raw, width: 8064, height: 6048, fileSize: 75_000_000)
    }
}
