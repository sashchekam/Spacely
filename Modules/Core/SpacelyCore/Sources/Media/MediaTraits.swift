import Foundation

/// Признаки файла, влияющие на категорию, исключения и способ сжатия.
///
/// Заполняются сканером из `mediaSubtypes`, `sourceType` и локальной истории.
/// `rawValue` хранится в SwiftData — биты существующих признаков не меняй.
public struct MediaTraits: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// Снимок экрана.
    public static let screenshot = MediaTraits(rawValue: 1 << 0)
    /// Live Photo: кадр + парное видео.
    public static let livePhoto = MediaTraits(rawValue: 1 << 1)
    /// HDR-фото или HDR-видео (HLG / Dolby Vision).
    public static let hdr = MediaTraits(rawValue: 1 << 2)
    /// Замедленное видео: эффект при экспорте «впекается».
    public static let slowMotion = MediaTraits(rawValue: 1 << 3)
    /// Кинематографическое видео: теряется управляемая глубина резкости.
    public static let cinematic = MediaTraits(rawValue: 1 << 4)
    /// Пространственное видео или фото: теряется стерео.
    public static let spatial = MediaTraits(rawValue: 1 << 5)
    /// Файл из общего альбома: перенести его в новый ассет нельзя.
    public static let sharedAlbum = MediaTraits(rawValue: 1 << 6)
    /// Есть правки в «Фото»: при сжатии они «впекаются».
    public static let edited = MediaTraits(rawValue: 1 << 7)
    /// Файл создан Spacely (есть в локальной истории сжатий).
    public static let compressedBySpacely = MediaTraits(rawValue: 1 << 8)
}
