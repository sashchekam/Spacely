import Foundation
import Photos

/// Размер ресурса ассета без загрузки файла.
///
/// Публичного API для этого нет: основной способ — недокументированный KVC-ключ `fileSize` у
/// `PHAssetResource` (размер известен и для файлов, которые лежат только в iCloud). Если ключ пропадёт
/// или его придётся убрать по требованию ревью, провайдер вернёт `nil`, и `MediaItem` получит
/// запасную оценку по длительности, разрешению и типу (`CompressionTuning.estimatedOriginalSize`).
public struct FileSizeProvider: Sendable {
    private let read: @Sendable (PHAssetResource) -> Int64?

    public init(read: @escaping @Sendable (PHAssetResource) -> Int64?) {
        self.read = read
    }

    /// Размер в байтах; `nil` — неизвестен.
    public func fileSize(of resource: PHAssetResource) -> Int64? {
        read(resource).flatMap { $0 > 0 ? $0 : nil }
    }

    /// KVC-ключ `fileSize`. Наличие свойства проверяется заранее: обращение к отсутствующему ключу
    /// бросает `NSUnknownKeyException` и роняет приложение.
    public static let keyValueCoding = FileSizeProvider { resource in
        guard resource.responds(to: NSSelectorFromString("fileSize")) else { return nil }
        return (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value
    }

    /// Размер всегда неизвестен — проверка запасной оценки.
    public static let unavailable = FileSizeProvider { _ in nil }
}
