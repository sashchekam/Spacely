import Foundation

/// Общие подписи о файлах: «12 видео», «3 фото», «5 файлов», «Видео, 3 мин 12 с, 1,2 ГБ».
///
/// Plural-варианты — в каталоге строк `SpacelyCore`. Фичи вставляют готовую строку в свои подписи.
public enum MediaPhrases {
    /// «12 видео» / «3 фото» / «5 файлов»: по типу файлов; `nil` — набор разных типов.
    public static func count(_ count: Int, kind: MediaKind?) -> String {
        switch kind {
        case .video: String(localized: "\(count) видео", bundle: .module)
        case .photo: String(localized: "\(count) фото", bundle: .module)
        case nil: String(localized: "\(count) файлов", bundle: .module)
        }
    }

    /// Общий тип файлов набора; `nil` — есть и фото, и видео (или набор пуст).
    public static func commonKind(of kinds: some Sequence<MediaKind>) -> MediaKind? {
        var iterator = kinds.makeIterator()
        guard let first = iterator.next() else { return nil }
        while let next = iterator.next() {
            if next != first { return nil }
        }
        return first
    }

    /// «Видео» / «Фото».
    public static func kindTitle(_ kind: MediaKind) -> String {
        switch kind {
        case .video: String(localized: "Видео", bundle: .module)
        case .photo: String(localized: "Фото", bundle: .module)
        }
    }

    /// Длительность видео «3:12» / «1:02:05».
    public static func duration(_ seconds: TimeInterval) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(seconds.rounded()).formatted(.time(pattern: pattern))
    }

    /// Подпись файла для VoiceOver: «Видео, 3 мин 12 с, 1,2 ГБ».
    public static func accessibilityDescription(of item: MediaItem) -> String {
        var parts = [kindTitle(item.kind)]
        if item.kind == .video, item.duration > 0 {
            parts.append(
                Duration.seconds(item.duration.rounded())
                    .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)))
        }
        parts.append(item.fileSize.formatted(.byteCount(style: .file)))
        return parts.joined(separator: ", ")
    }
}
