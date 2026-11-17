import CoreLocation
import Foundation
import Photos
import SpacelyCore
import Testing
import os

/// Настоящая галерея симулятора для интеграционных тестов.
///
/// Тесты идут в процессе приложения (TEST_HOST) и пользуются выданным ему доступом. Удалять файлы
/// без системного диалога нельзя, поэтому созданные ассеты записываются в `UserDefaults` приложения,
/// а удаляет их UI-тест `LibraryDeletionUITests` (`scripts/sim.sh integration` запускает его последним).
enum TestLibrary {
    /// Тот же ключ читает `DeletionCheckView` в приложении.
    static let createdAssetsKey = "SpacelyIntegrationTestAssetIDs"

    static func requireFullAccess() throws {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        try #require(
            status == .authorized,
            "Нет полного доступа к галерее (статус \(status.rawValue)). Запускайте через scripts/sim.sh integration: он выдаёт доступ."
        )
    }

    /// Метаданные «Фото» для созданного оригинала.
    struct AssetOptions: Sendable {
        var originalFilename: String
        var creationDate: Date?
        var latitude: Double?
        var longitude: Double?
        var isFavorite = false
        var isHidden = false
        var albumIDs: [String] = []
    }

    /// Создать «оригинал» из файла. Место съёмки в «Фото» может отличаться от GPS в файле —
    /// как после правки в «Информации».
    ///
    /// - Parameter pairedVideo: видео Live Photo к фото (идентификатор пары — в обоих файлах,
    ///   см. `livePhotoIdentifier` у фикстур).
    static func createAsset(
        from file: URL, kind: MediaKind, pairedVideo: URL? = nil, options: AssetOptions
    ) async throws -> String {
        let createdID = OSAllocatedUnfairLock<String?>(initialState: nil)
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let resourceOptions = PHAssetResourceCreationOptions()
            resourceOptions.originalFilename = options.originalFilename
            request.addResource(with: kind == .video ? .video : .photo, fileURL: file, options: resourceOptions)
            if let pairedVideo {
                let videoOptions = PHAssetResourceCreationOptions()
                videoOptions.originalFilename =
                    (options.originalFilename as NSString).deletingPathExtension + ".MOV"
                request.addResource(with: .pairedVideo, fileURL: pairedVideo, options: videoOptions)
            }
            if let date = options.creationDate {
                request.creationDate = date
            }
            if let latitude = options.latitude, let longitude = options.longitude {
                request.location = CLLocation(latitude: latitude, longitude: longitude)
            }
            request.isFavorite = options.isFavorite
            request.isHidden = options.isHidden
            guard let placeholder = request.placeholderForCreatedAsset else { return }
            createdID.withLock { $0 = placeholder.localIdentifier }
            PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: options.albumIDs, options: nil)
                .enumerateObjects { album, _, _ in
                    PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
                }
        }
        let id = try #require(createdID.withLock { $0 })
        register(id)
        return id
    }

    /// Альбом с таким названием; создаётся при первом запуске и остаётся в галерее симулятора.
    static func album(named title: String) async throws -> String {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", title)
        if let album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options)
            .firstObject
        {
            return album.localIdentifier
        }
        let createdID = OSAllocatedUnfairLock<String?>(initialState: nil)
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            let id = request.placeholderForCreatedAssetCollection.localIdentifier
            createdID.withLock { $0 = id }
        }
        return try #require(createdID.withLock { $0 })
    }

    /// Ассет по ID, включая скрытые.
    static func asset(_ id: String) -> PHAsset? {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: options).firstObject
    }

    static func albumIDs(containing asset: PHAsset) -> Set<String> {
        var ids = Set<String>()
        PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
            .enumerateObjects { album, _, _ in ids.insert(album.localIdentifier) }
        return ids
    }

    /// Запомнить ассет для удаления UI-тестом.
    static func register(_ id: String) {
        let defaults = UserDefaults.standard
        var ids = defaults.stringArray(forKey: createdAssetsKey) ?? []
        ids.append(id)
        defaults.set(ids, forKey: createdAssetsKey)
    }
}
