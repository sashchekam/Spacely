import CoreLocation
import Foundation
import Photos

/// Метаданные оригинала, которые переносятся в новый ассет (спецификация, «Что переносится в новый ассет»).
///
/// | Данные | Перенос |
/// | --- | --- |
/// | Дата съёмки | да — иначе файл окажется в конце галереи |
/// | Геолокация | да, если не включено «Удалять геолокацию» |
/// | Избранное, скрытое | да |
/// | Обычные альбомы | да — `PHAssetCollectionChangeRequest` |
/// | Общие альбомы | нет — API нет; файлы из них исключены по умолчанию |
/// | Люди, подписи, лица | нет — «Фото» распознает лица заново |
/// | EXIF | внутри файла, переносят компрессоры |
///
/// Дата и место берутся из «Фото», а не из файла: пользователь мог их поправить в «Информации».
struct TransferredMetadata: @unchecked Sendable {
    var creationDate: Date?
    /// `CLLocation` неизменяем — поэтому структура `@unchecked Sendable`.
    var location: CLLocation?
    var isFavorite: Bool
    var isHidden: Bool
    /// `localIdentifier` обычных альбомов, куда добавить новый ассет.
    var albumIDs: [String]

    /// Альбом, в котором лежит оригинал.
    struct Album: Hashable {
        var id: String
        /// Создан пользователем (`.albumRegular`), а не синхронизирован с компьютера, не общий и т. п.
        var isRegular: Bool
        var canAddAssets: Bool
    }

    init(
        creationDate: Date?,
        location: CLLocation?,
        isFavorite: Bool,
        isHidden: Bool,
        albums: [Album],
        removesLocation: Bool
    ) {
        self.creationDate = creationDate
        self.location = removesLocation ? nil : location
        self.isFavorite = isFavorite
        self.isHidden = isHidden
        // В общие и синхронизированные альбомы добавлять нельзя — PhotoKit бросит исключение.
        self.albumIDs = albums.filter { $0.isRegular && $0.canAddAssets }.map(\.id)
    }

    init(_ original: PHAsset, removesLocation: Bool) {
        var albums: [Album] = []
        PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
            .enumerateObjects { collection, _, _ in
                albums.append(
                    Album(
                        id: collection.localIdentifier,
                        isRegular: collection.assetCollectionSubtype == .albumRegular,
                        canAddAssets: collection.canPerform(.addContent)
                    ))
            }
        self.init(
            creationDate: original.creationDate,
            location: original.location,
            isFavorite: original.isFavorite,
            isHidden: original.isHidden,
            albums: albums,
            removesLocation: removesLocation
        )
    }

    /// Свойства нового ассета. Альбомы добавляются отдельно — им нужен placeholder.
    func apply(to request: PHAssetChangeRequest) {
        if let creationDate {
            request.creationDate = creationDate
        }
        // nil тоже записываем: место съёмки берётся из «Фото», а не из файла.
        request.location = location
        request.isFavorite = isFavorite
        request.isHidden = isHidden
    }
}

/// Имя файла результата для «Информации» в «Фото»: имя оригинала с расширением результата.
///
/// `IMG_1234.JPG` → `IMG_1234.HEIC`, `IMG_1234.MOV` → `IMG_1234.MOV`. Регистр расширения — как у оригинала.
enum ResultFilename {
    static func make(originalFilename: String?, resultExtension: String) -> String? {
        guard let originalFilename, !originalFilename.isEmpty, !resultExtension.isEmpty else { return nil }
        let original = originalFilename as NSString
        let base = original.deletingPathExtension
        guard !base.isEmpty else { return nil }
        let originalExtension = original.pathExtension
        let isLowercase = !originalExtension.isEmpty && originalExtension == originalExtension.lowercased()
        let pathExtension = isLowercase ? resultExtension.lowercased() : resultExtension.uppercased()
        return "\(base).\(pathExtension)"
    }
}
