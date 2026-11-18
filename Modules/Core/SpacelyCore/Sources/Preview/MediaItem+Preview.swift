import Foundation

extension MediaItem {
    /// Fake library for clients' `previewValue`, SwiftUI previews and `-SpacelyMock YES`.
    ///
    /// Deterministic: the same `id`s and values on every launch (UI tests and `compare/<category>?item=<id>` routes
    /// rely on them). Covers all categories, large videos and every exclusion reason.
    public static let previewLibrary: [MediaItem] = {
        var items: [MediaItem] = []
        var day = 0
        func add(
            _ id: String, _ kind: MediaKind, _ size: (Int, Int), format: PhotoFormat? = nil,
            duration: TimeInterval = 0, bytes: Int64, pairedVideo: Int64 = 0, traits: MediaTraits = []
        ) {
            day += 1
            items.append(
                MediaItem(
                    id: "preview-\(id)",
                    kind: kind,
                    photoFormat: format,
                    pixelWidth: size.0,
                    pixelHeight: size.1,
                    duration: duration,
                    fileSize: bytes + pairedVideo,
                    pairedVideoSize: pairedVideo,
                    // The first file is from 2026-11-15, each next one a day older.
                    creationDate: Date(timeIntervalSince1970: 1_794_787_200 - Double(day) * 86_400),
                    traits: traits
                ))
        }
        let uhd = (3840, 2160)
        let fullHD = (1920, 1080)

        // Video: 4K60 ≈ 400 MB/min, 4K30 ≈ 170 MB/min, 1080p30 ≈ 60 MB/min.
        add("video-1", .video, uhd, duration: 75, bytes: 500_000_000, traits: .hdr)
        add("video-2", .video, uhd, duration: 160, bytes: 1_070_000_000, traits: .hdr)
        add("video-3", .video, uhd, duration: 200, bytes: 566_000_000)
        add("video-4", .video, uhd, duration: 40, bytes: 113_000_000)
        for index in 5...10 {
            add("video-\(index)", .video, fullHD, duration: Double(index * 15), bytes: Int64(index * 15_000_000))
        }
        add("video-slowmo", .video, fullHD, duration: 12, bytes: 72_000_000, traits: .slowMotion)
        add("video-cinematic", .video, fullHD, duration: 50, bytes: 60_000_000, traits: .cinematic)
        add("video-spatial", .video, (2200, 2200), duration: 30, bytes: 110_000_000, traits: .spatial)
        add("video-compressed", .video, fullHD, duration: 60, bytes: 25_000_000, traits: .compressedBySpacely)
        add("video-small", .video, (1280, 720), duration: 20, bytes: 4_000_000)

        for index in 1...3 {
            add("raw-\(index)", .photo, (8064, 6048), format: .raw, bytes: 75_000_000)
        }
        add("raw-4", .photo, (4032, 3024), format: .raw, bytes: 25_000_000)

        for index in 1...8 {
            add(
                "screenshot-\(index)", .photo, (1179, 2556), format: .png, bytes: Int64(1_200_000 + index * 150_000),
                traits: .screenshot)
        }

        // JPEG and 48 MP HEIC (Live Photo with a ≈4 MB video) compress well; light 12 MP HEIC are "not worth
        // compressing".
        for index in 1...6 {
            add("photo-jpeg-\(index)", .photo, (4032, 3024), format: .jpeg, bytes: Int64(3_800_000 + index * 200_000))
        }
        for index in 1...4 {
            add(
                "photo-48mp-\(index)", .photo, (8064, 6048), format: .heic, bytes: 12_000_000, pairedVideo: 4_000_000,
                traits: .livePhoto)
        }
        for index in 1...6 {
            add("photo-heic-\(index)", .photo, (4032, 3024), format: .heic, bytes: 1_600_000)
        }
        add("photo-shared", .photo, (2048, 1536), format: .jpeg, bytes: 1_500_000, traits: .sharedAlbum)
        add("photo-gif", .photo, (480, 480), format: .gif, bytes: 3_000_000)
        return items
    }()
}
