import Foundation

/// Оригинал файла галереи во временной папке — вход компрессора.
///
/// Живая реализация — `PhotoKitOriginalLoader` в модуле `PhotoLibrary`. Берётся текущая версия файла:
/// у отредактированного — с правками (они «впекаются» в результат, см. `MediaTraits.edited`).
public protocol OriginalLoader: Sendable {
    /// Скопировать оригинал в `directory`; при необходимости — загрузить из iCloud.
    ///
    /// Копии принадлежат вызывающему: их нужно удалить после сжатия (`LoadedOriginal.fileURLs`).
    /// Отмена — через отмену задачи.
    ///
    /// - Parameters:
    ///   - allowsDownload: `false` — если оригинала нет на устройстве, бросить `LibraryError.downloadRequired`,
    ///     ничего не загружая. Так очередь узнаёт, что перед загрузкой нужно проверить место и на неё.
    ///   - includesPairedVideo: у Live Photo скопировать и парное видео текущей версии.
    ///   - progress: доля загрузки из iCloud, 0…1. Для файлов на устройстве может не вызываться.
    ///     Вызывается с произвольного потока.
    func loadOriginal(
        of assetID: String,
        into directory: URL,
        allowsDownload: Bool,
        includesPairedVideo: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> LoadedOriginal
}

/// Копия оригинала во временной папке.
public struct LoadedOriginal: Hashable, Sendable {
    /// Фото или видео.
    public var fileURL: URL
    /// Парное видео Live Photo; `nil` — его не просили или у текущей версии его нет (Live выключен в правке).
    public var pairedVideoURL: URL?
    /// Видео, которое «Фото» собирают из файла (замедленное), — как именно.
    public var timeline: VideoTimeline?

    public init(fileURL: URL, pairedVideoURL: URL? = nil, timeline: VideoTimeline? = nil) {
        self.fileURL = fileURL
        self.pairedVideoURL = pairedVideoURL
        self.timeline = timeline
    }

    /// Все скопированные файлы.
    public var fileURLs: [URL] { [fileURL] + (pairedVideoURL.map { [$0] } ?? []) }
}

/// Запись результатов в галерею. Живая реализация — `PhotoKitLibraryWriter` в модуле `LibraryWriter`.
public protocol MediaLibraryWriter: Sendable {
    /// Сохранить сжатый файл новым ассетом и перенести метаданные оригинала — одним `performChanges`.
    ///
    /// Оригинал не меняется. Файл результата при успехе перемещается в галерею (на диске его больше нет).
    ///
    /// - Returns: `localIdentifier` нового ассета.
    func save(_ request: SaveRequest) async throws -> String

    /// Удалить оригиналы одним системным подтверждением. Файлы, которых уже нет, пропускаются.
    ///
    /// Если пользователь отказался, бросает `LibraryError.deletionDeclined`, ничего не удалив.
    func deleteAssets(withIDs ids: [String]) async throws
}

/// Что сохранить в галерею.
public struct SaveRequest: Hashable, Sendable {
    /// Сжатый файл (HEIC или MOV) во временной папке.
    public var fileURL: URL
    /// Парное видео Live Photo: сохраняется вместе с кадром одним ассетом.
    public var pairedVideoURL: URL?
    public var kind: MediaKind
    /// `localIdentifier` оригинала: с него переносятся метаданные.
    public var originalAssetID: String
    /// «Удалять геолокацию»: не переносить место съёмки.
    public var removesLocation: Bool

    public init(
        fileURL: URL, pairedVideoURL: URL? = nil, kind: MediaKind, originalAssetID: String,
        removesLocation: Bool = false
    ) {
        self.fileURL = fileURL
        self.pairedVideoURL = pairedVideoURL
        self.kind = kind
        self.originalAssetID = originalAssetID
        self.removesLocation = removesLocation
    }
}

/// Ошибки работы с галереей. Очередь показывает их в списке неудач и продолжает работу.
public enum LibraryError: Error, Hashable, Sendable {
    /// Файла больше нет в галерее или он недоступен (удалён, вне ограниченного доступа).
    case assetNotFound
    /// Оригинал только в iCloud, а загрузка не разрешена (`allowsDownload: false`).
    case downloadRequired
    /// Оригинал не удалось получить: нет сети, ошибка iCloud, формат не поддерживается.
    case loadFailed(String)
    /// Свободного места не хватает: нужно `required`, свободно `available`, байт.
    case insufficientSpace(required: Int64, available: Int64)
    /// Галерея не приняла новый файл.
    case saveFailed(String)
    /// Пользователь отказался удалять оригиналы в системном диалоге.
    case deletionDeclined
    case deletionFailed(String)
}
