import Foundation

/// Shared file captions ("12 видео", "3 фото", "5 файлов"). Plural variants live in the `SpacelyCore` string catalog.
public enum MediaPhrases {
    /// `nil` kind means mixed types.
    public static func count(_ count: Int, kind: MediaKind?) -> String {
        switch kind {
        case .video: String(localized: "\(count) видео", bundle: .module)
        case .photo: String(localized: "\(count) фото", bundle: .module)
        case nil: String(localized: "\(count) файлов", bundle: .module)
        }
    }

    /// `nil` if there are both photos and videos (or the set is empty).
    public static func commonKind(of kinds: some Sequence<MediaKind>) -> MediaKind? {
        var iterator = kinds.makeIterator()
        guard let first = iterator.next() else { return nil }
        while let next = iterator.next() {
            if next != first { return nil }
        }
        return first
    }

    /// The type of a single file ("Video · 1:23"). Separate keys: the category names spelled the same in Russian are
    /// plural in other languages ("Videos").
    public static func kindTitle(_ kind: MediaKind) -> String {
        switch kind {
        case .video: String(localized: "media.kind.video", defaultValue: "Видео", bundle: .module)
        case .photo: String(localized: "media.kind.photo", defaultValue: "Фото", bundle: .module)
        }
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
        return Duration.seconds(seconds.rounded()).formatted(.time(pattern: pattern))
    }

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
