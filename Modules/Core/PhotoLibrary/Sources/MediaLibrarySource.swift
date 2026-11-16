import Foundation
import SpacelyCore

/// Источник файлов галереи для сканера. Живая реализация — `PhotoKitLibrary`, в тестах — фейк.
///
/// Токен изменений непрозрачен для сканера: это архив `PHPersistentChangeToken`, который
/// хранится между запусками и позволяет обработать только изменения с прошлого раза.
public protocol MediaLibrarySource: Sendable {
    /// Есть ли доступ на чтение. Не вызывает системный запрос доступа.
    var canRead: Bool { get }

    /// Токен текущего состояния галереи — запоминается перед сканированием с нуля.
    func currentChangeToken() async -> Data?

    /// `localIdentifier` всех файлов, которые учитывает сканер.
    func allAssetIDs() async -> [String]

    /// Метаданные файлов. Удалённые и недоступные (скрытые, вне ограниченного доступа) пропускаются.
    func items(for ids: [String]) async -> [MediaItem]

    /// Какие файлы добавлены, изменены или удалены после `token`.
    ///
    /// Бросает ошибку, если токен устарел или не читается, — тогда нужно сканирование с нуля.
    func changes(since token: Data) async throws -> LibraryChanges

    /// Сигнал «галерея изменилась». Поток живёт, пока его читают; частые сигналы склеиваются.
    func changeNotifications() -> AsyncStream<Void>
}

/// Изменения галереи после токена.
public struct LibraryChanges: Hashable, Sendable {
    /// Добавленные, изменённые и удалённые файлы — вместе: сканер перечитывает каждый,
    /// и всё, что не нашлось, удаляет из кэша.
    public var assetIDs: Set<String>
    /// Токен после этих изменений.
    public var token: Data

    public init(assetIDs: Set<String>, token: Data) {
        self.assetIDs = assetIDs
        self.token = token
    }
}
