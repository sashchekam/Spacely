import Foundation

/// Всё, что определяет результат сжатия пачки файлов. Хранится в очереди (JSON), поэтому `Codable`.
public struct CompressionSettings: Codable, Hashable, Sendable {
    public var video: VideoSettings
    public var photo: PhotoSettings
    /// «Сохранять Live Photo»: сжимать кадр и парное видео; выкл. — превращать в статичное фото.
    public var keepsLivePhotos: Bool
    /// «Удалять геолокацию» из сжатых файлов.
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

    /// Пресет, которому соответствуют параметры видео и фото; `nil` — «Свои» (изменены в «Дополнительно»).
    ///
    /// Кодек в пресет не входит: это отдельный выбор (HEVC или H.264 для совместимости), который сохраняется
    /// при смене пресета и задаётся по умолчанию в настройках.
    public var preset: CompressionPreset? {
        CompressionPreset.allCases.first {
            var presetVideo = VideoSettings(preset: $0)
            presetVideo.codec = video.codec
            return video == presetVideo && photo == PhotoSettings(preset: $0)
        }
    }

    /// Выбрать пресет: заменяет параметры видео и фото, кроме кодека; остальные настройки не трогает.
    public mutating func apply(_ preset: CompressionPreset) {
        let codec = video.codec
        video = VideoSettings(preset: preset)
        video.codec = codec
        photo = PhotoSettings(preset: preset)
    }
}

/// Что делать с оригиналом. В обоих режимах создаётся новый ассет.
///
/// `rawValue` хранится в SwiftData и настройках — не меняй его у существующих значений.
public enum SaveMode: String, CaseIterable, Codable, Hashable, Sendable {
    /// Оригиналы удаляются одним системным подтверждением в конце пачки.
    case replace
    /// Оригиналы остаются; удалить их можно позже на экране результата.
    case copy

    /// Временное значение по умолчанию — см. «Открытые вопросы» в PLAN.md.
    public static let `default`: Self = .replace

    public var title: LocalizedStringResource {
        switch self {
        case .replace: LocalizedStringResource("Заменить оригиналы", bundle: .module)
        case .copy: LocalizedStringResource("Сохранить копии", bundle: .module)
        }
    }
}
