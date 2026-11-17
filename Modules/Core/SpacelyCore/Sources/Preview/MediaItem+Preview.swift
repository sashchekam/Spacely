import Foundation

extension MediaItem {
    /// Фейковая галерея для `previewValue` клиентов, SwiftUI Previews и режима `-SpacelyMock YES`.
    ///
    /// Детерминирована: одинаковые `id` и значения при каждом запуске (на них опираются UI-тесты и маршруты
    /// `compare/<категория>?item=<id>`). Есть все категории, крупные видео и все причины исключения.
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
                    // Первый файл — 15.11.2026, каждый следующий — на день старше.
                    creationDate: Date(timeIntervalSince1970: 1_794_787_200 - Double(day) * 86_400),
                    traits: traits
                ))
        }
        let uhd = (3840, 2160)
        let fullHD = (1920, 1080)

        // Видео: 4K60 ≈ 400 МБ/мин, 4K30 ≈ 170 МБ/мин, 1080p30 ≈ 60 МБ/мин.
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

        // ProRAW 48 и 12 Мп.
        for index in 1...3 {
            add("raw-\(index)", .photo, (8064, 6048), format: .raw, bytes: 75_000_000)
        }
        add("raw-4", .photo, (4032, 3024), format: .raw, bytes: 25_000_000)

        // PNG-скриншоты iPhone.
        for index in 1...8 {
            add(
                "screenshot-\(index)", .photo, (1179, 2556), format: .png, bytes: Int64(1_200_000 + index * 150_000),
                traits: .screenshot)
        }

        // Фото: JPEG и HEIC 48 Мп (Live Photo с видео ≈4 МБ) сжимаются хорошо, лёгкие HEIC 12 Мп — «Не стоит сжимать».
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
