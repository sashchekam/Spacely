import Foundation

/// Почему очередь не берёт файл. Такие файлы пропускаются при постановке в очередь.
public enum QueueRestriction: Hashable, Sendable, CaseIterable {
    /// Формат не сжимается (GIF и анимации).
    case unsupportedFormat

    /// Короткая подпись для бейджа на превью.
    public var title: LocalizedStringResource {
        switch self {
        case .unsupportedFormat: LocalizedStringResource("Не сжимается", bundle: .module)
        }
    }

    /// Пояснение в шторке сжатия: почему файлы пропускаются.
    public var explanation: LocalizedStringResource {
        switch self {
        case .unsupportedFormat:
            LocalizedStringResource("GIF и анимации не сжимаются.", bundle: .module)
        }
    }
}

extension MediaItem {
    /// `nil` — очередь сожмёт файл с этими настройками.
    ///
    /// Live Photo сжимается парой «кадр + видео» или, с выключенным «Сохранять Live Photo», в статичное фото;
    /// замедленное видео — с эффектом замедления, как его показывают «Фото».
    public func queueRestriction(settings: CompressionSettings) -> QueueRestriction? {
        if category == nil { return .unsupportedFormat }
        return nil
    }
}
