import Foundation

/// Файл галереи глазами домена: только метаданные, без PhotoKit.
///
/// Сканер строит его из `PHAsset` и ресурсов ассета; вся логика расчётов работает с ним,
/// поэтому тестируется без доступа к галерее.
public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
    /// `PHAsset.localIdentifier`.
    public var id: String
    public var kind: MediaKind
    /// Формат исходного фото; у видео — `nil`.
    public var photoFormat: PhotoFormat?
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Длительность видео в секундах; у фото — 0.
    public var duration: TimeInterval
    /// Сколько места занимает файл, байт.
    ///
    /// Пока это размер основного ресурса (фото или видео); парное видео Live Photo учитывается на этапе 7.
    public var fileSize: Int64
    /// Размер не прочитан, а оценён по длительности, разрешению и типу (запасной путь `FileSizeProvider`).
    public var isFileSizeEstimated: Bool
    public var creationDate: Date?
    public var traits: MediaTraits

    public init(
        id: String,
        kind: MediaKind,
        photoFormat: PhotoFormat? = nil,
        pixelWidth: Int,
        pixelHeight: Int,
        duration: TimeInterval = 0,
        fileSize: Int64,
        isFileSizeEstimated: Bool = false,
        creationDate: Date? = nil,
        traits: MediaTraits = []
    ) {
        self.id = id
        self.kind = kind
        self.photoFormat = photoFormat
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.fileSize = fileSize
        self.isFileSizeEstimated = isFileSizeEstimated
        self.creationDate = creationDate
        self.traits = traits
    }
}

extension MediaItem {
    /// Основная категория на главном экране; `nil` — файл не сжимается (GIF).
    ///
    /// Подкатегория «Крупные видео» сюда не входит — см. `categories`.
    public var category: MediaCategory? {
        switch kind {
        case .video:
            return .videos
        case .photo:
            let format = photoFormat ?? .other
            guard format.isCompressible else { return nil }
            if format == .raw { return .raw }
            if traits.contains(.screenshot) { return .screenshots }
            return .photos
        }
    }

    /// Все категории файла, включая подкатегорию «Крупные видео».
    public var categories: Set<MediaCategory> {
        guard let category else { return [] }
        var result: Set<MediaCategory> = [category]
        if kind == .video, fileSize > CompressionRules.largeVideoThreshold {
            result.insert(.largeVideos)
        }
        return result
    }

    public func belongs(to category: MediaCategory) -> Bool {
        categories.contains(category)
    }
}
