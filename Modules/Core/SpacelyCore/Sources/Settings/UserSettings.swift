import Foundation
import Sharing

/// Настройки пользователя: значения по умолчанию для новой пачки и правила отбора файлов.
///
/// Общие для всех экранов: `@Shared(.userSettings)`. Хранятся в JSON-файле; отсутствующие поля читаются
/// значениями по умолчанию, поэтому новые настройки не ломают сохранённый файл. Имена ключей и `rawValue`
/// вложенных перечислений не меняй.
public struct UserSettings: Codable, Hashable, Sendable {
    /// Пресет новой пачки.
    public var preset: CompressionPreset
    /// «Заменить оригиналы» или «Сохранить копии» — можно сменить для каждой пачки.
    public var saveMode: SaveMode
    /// Кодек видео: HEVC или H.264 для совместимости.
    public var videoCodec: VideoCodec
    /// «Удалять геолокацию» из сжатых файлов.
    public var removesLocation: Bool
    /// «Сохранять Live Photo»: выкл. — Live Photo сжимаются в статичное фото.
    public var keepsLivePhotos: Bool
    /// Какие файлы не выбираются автоматически.
    public var exclusions: ExclusionSettings
    /// Колонки сетки в списке медиа — выбираются прямо в списке.
    public var browserColumns: GridColumns

    public init(
        preset: CompressionPreset = .default,
        saveMode: SaveMode = .default,
        videoCodec: VideoCodec = .hevc,
        removesLocation: Bool = false,
        keepsLivePhotos: Bool = true,
        exclusions: ExclusionSettings = .default,
        browserColumns: GridColumns = .default
    ) {
        self.preset = preset
        self.saveMode = saveMode
        self.videoCodec = videoCodec
        self.removesLocation = removesLocation
        self.keepsLivePhotos = keepsLivePhotos
        self.exclusions = exclusions
        self.browserColumns = browserColumns
    }

    /// Настройки новой пачки: пресет, кодек и переключатели.
    public var compressionSettings: CompressionSettings {
        var settings = CompressionSettings(preset: preset)
        settings.video.codec = videoCodec
        settings.removesLocation = removesLocation
        settings.keepsLivePhotos = keepsLivePhotos
        return settings
    }

    /// Прогноз по настройкам новой пачки — для «Можно освободить» и бейджей.
    public var estimator: SavingsEstimator {
        SavingsEstimator(settings: compressionSettings)
    }

    /// Настройки без оформления (колонок сетки). Подписчики, которые пересчитывают прогнозы, сравнивают их,
    /// чтобы смена колонок ничего не пересчитывала.
    public var ignoringLayout: UserSettings {
        var settings = self
        settings.browserColumns = .default
        return settings
    }

    private enum CodingKeys: String, CodingKey {
        case preset, saveMode, videoCodec, removesLocation, keepsLivePhotos, exclusions, browserColumns
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = UserSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            // Неизвестное значение (например, удалённый пресет) — как отсутствующее.
            ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        self.init(
            preset: value(.preset, defaults.preset),
            saveMode: value(.saveMode, defaults.saveMode),
            videoCodec: value(.videoCodec, defaults.videoCodec),
            removesLocation: value(.removesLocation, defaults.removesLocation),
            keepsLivePhotos: value(.keepsLivePhotos, defaults.keepsLivePhotos),
            exclusions: value(.exclusions, defaults.exclusions),
            browserColumns: value(.browserColumns, defaults.browserColumns)
        )
    }
}

/// Сколько превью в ряду сетки списка медиа: ровно столько колонок в compact-ширине (iPhone, средняя колонка
/// iPad); в regular-ширине сетка адаптивная, и значение задаёт размер превью.
///
/// `rawValue` хранится в настройках пользователя — не меняй его у существующих значений.
public enum GridColumns: Int, CaseIterable, Codable, Hashable, Sendable {
    case three = 3
    case four = 4
    case five = 5

    public static let `default`: GridColumns = .three
}

extension SharedReaderKey where Self == FileStorageKey<UserSettings>.Default {
    /// Настройки пользователя в `Application Support/UserSettings.json`.
    ///
    /// В тестах и превью (`-SpacelyMock YES`) — в памяти: `FileStorage` подменяется зависимостью `defaultFileStorage`.
    public static var userSettings: Self {
        Self[
            .fileStorage(.applicationSupportDirectory.appending(component: "UserSettings.json")),
            default: UserSettings()
        ]
    }
}

extension LibrarySummary {
    /// Суммы экономии с пресетом и исключениями из настроек пользователя.
    public init(items: some Sequence<MediaItem>, settings: UserSettings) {
        self.init(items: items, estimator: settings.estimator, exclusions: settings.exclusions)
    }
}

extension Sequence where Element == MediaItem {
    /// Выбранные по умолчанию файлы категории с настройками пользователя.
    public func defaultSelection(in category: MediaCategory, settings: UserSettings) -> [MediaItem] {
        defaultSelection(in: category, settings: settings.compressionSettings, exclusions: settings.exclusions)
    }
}
