import Foundation

/// Почему файл не выбирается по умолчанию. Любую причину можно отключить в настройках.
///
/// `rawValue` хранится в настройках пользователя — не меняй его у существующих значений.
public enum ExclusionReason: String, CaseIterable, Codable, Hashable, Sendable {
    /// Ожидаемая экономия меньше 20% — «Не стоит сжимать».
    case lowSavings = "low-savings"
    /// Замедленное видео: эффект «впекается», теряется редактируемость.
    case slowMotion = "slow-motion"
    /// Кинематографическое видео: теряется управляемая глубина резкости.
    case cinematic
    /// Пространственное видео: теряется стерео.
    case spatial
    /// Файл из общего альбома: перенести его в новый ассет нельзя.
    case sharedAlbum = "shared-album"
    /// Файл уже сжат приложением.
    case alreadyCompressed = "already-compressed"

    public var title: LocalizedStringResource {
        switch self {
        case .lowSavings: LocalizedStringResource("Не стоит сжимать", bundle: .module)
        case .slowMotion: LocalizedStringResource("Замедленное видео", bundle: .module)
        case .cinematic: LocalizedStringResource("Киноэффект", bundle: .module)
        case .spatial: LocalizedStringResource("Пространственное видео", bundle: .module)
        case .sharedAlbum: LocalizedStringResource("Из общего альбома", bundle: .module)
        case .alreadyCompressed: LocalizedStringResource("Уже сжато", bundle: .module)
        }
    }

    /// Все причины, которые относятся к файлу, — независимо от настроек (для бейджей и фильтров).
    public static func reasons(for item: MediaItem, estimate: SavingsEstimate) -> Set<ExclusionReason> {
        var reasons: Set<ExclusionReason> = []
        if !estimate.isWorthCompressing { reasons.insert(.lowSavings) }
        let traitReasons: [(MediaTraits, ExclusionReason)] = [
            (.slowMotion, .slowMotion),
            (.cinematic, .cinematic),
            (.spatial, .spatial),
            (.sharedAlbum, .sharedAlbum),
            (.compressedBySpacely, .alreadyCompressed),
        ]
        for (trait, reason) in traitReasons where item.traits.contains(trait) {
            reasons.insert(reason)
        }
        return reasons
    }
}

/// Какие причины исключения действуют (настройки «Исключения»). По умолчанию — все.
public struct ExclusionSettings: Codable, Hashable, Sendable {
    public var activeReasons: Set<ExclusionReason>

    public init(activeReasons: Set<ExclusionReason> = Set(ExclusionReason.allCases)) {
        self.activeReasons = activeReasons
    }

    public static let `default` = ExclusionSettings()

    /// Выбирается ли файл автоматически («Можно освободить», «Выбрать все»).
    public func isSelectedByDefault(_ item: MediaItem, estimate: SavingsEstimate) -> Bool {
        ExclusionReason.reasons(for: item, estimate: estimate).isDisjoint(with: activeReasons)
    }
}
