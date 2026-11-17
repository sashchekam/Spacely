import Foundation
import Photos
import SpacelyCore
import os

/// Запись результатов сжатия в галерею через PhotoKit.
///
/// В обоих режимах («Заменить» и «Копия») создаётся новый ассет: правка «на месте» через
/// `PHContentEditingOutput` хранит оригинал и место не освобождает. Метаданные, которых нет в файле
/// (дата и место съёмки в том виде, как их видит «Фото», избранное, скрытое, альбомы), переносятся
/// в том же `performChanges`, что и создание. EXIF уже внутри файла — его переносят компрессоры.
/// Live Photo сохраняется одним ассетом из кадра (`.photo`) и парного видео (`.pairedVideo`): «Фото» собирают
/// пару по общему идентификатору в метаданных обоих файлов.
public struct PhotoKitLibraryWriter: MediaLibraryWriter {
    private static let logger = Logger(subsystem: "Spacely", category: "LibraryWriter")

    public init() { }

    public func save(_ request: SaveRequest) async throws -> String {
        try Task.checkCancellation()
        guard let original = Self.asset(withID: request.originalAssetID) else { throw LibraryError.assetNotFound }
        let metadata = TransferredMetadata(original, removesLocation: request.removesLocation)
        let resourceType: PHAssetResourceType = request.kind == .video ? .video : .photo
        var resources = [
            NewResource(
                type: resourceType, fileURL: request.fileURL,
                filename: ResultFilename.make(
                    originalFilename: Self.originalFilename(of: original, type: resourceType),
                    resultExtension: request.fileURL.pathExtension))
        ]
        if let pairedVideoURL = request.pairedVideoURL {
            resources.append(
                NewResource(
                    type: .pairedVideo, fileURL: pairedVideoURL,
                    filename: ResultFilename.make(
                        originalFilename: Self.originalFilename(of: original, type: .pairedVideo),
                        resultExtension: pairedVideoURL.pathExtension)))
        }
        let createdID = OSAllocatedUnfairLock<String?>(initialState: nil)

        do {
            try await PHPhotoLibrary.shared().performChanges { [resources] in
                let creation = PHAssetCreationRequest.forAsset()
                for resource in resources {
                    let options = PHAssetResourceCreationOptions()
                    // Файл переезжает в галерею без копии: временный файл исчезает, место не удваивается.
                    options.shouldMoveFile = true
                    options.originalFilename = resource.filename
                    creation.addResource(with: resource.type, fileURL: resource.fileURL, options: options)
                }
                metadata.apply(to: creation)

                guard let placeholder = creation.placeholderForCreatedAsset else { return }
                createdID.withLock { $0 = placeholder.localIdentifier }
                let albums = PHAssetCollection.fetchAssetCollections(
                    withLocalIdentifiers: metadata.albumIDs, options: nil)
                albums.enumerateObjects { album, _, _ in
                    PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray)
                }
            }
        } catch {
            Self.logger.error("Не удалось сохранить результат: \(String(describing: error), privacy: .public)")
            throw LibraryError.saveFailed(error.localizedDescription)
        }

        guard let id = createdID.withLock({ $0 }) else {
            throw LibraryError.saveFailed("Новый файл не появился в галерее")
        }
        // Скрытый результат при заблокированном альбоме «Скрытые» PhotoKit не отдаёт — его не проверяем,
        // иначе сохранённый файл посчитался бы ошибкой, а повтор создал бы дубль.
        if !metadata.isHidden, Self.asset(withID: id) == nil {
            throw LibraryError.saveFailed("Новый файл не появился в галерее")
        }
        return id
    }

    public func deleteAssets(withIDs ids: [String]) async throws {
        // Без найденных файлов `performChanges` не нужен — и системный диалог не появится.
        guard !ids.isEmpty, Self.fetchAssets(withIDs: ids).count > 0 else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(Self.fetchAssets(withIDs: ids))
            }
        } catch {
            let libraryError = Self.deletionError(error)
            if libraryError != .deletionDeclined {
                Self.logger.error("Не удалось удалить оригиналы: \(String(describing: error), privacy: .public)")
            }
            throw libraryError
        }
    }
}

// MARK: - PhotoKit

extension PhotoKitLibraryWriter {
    /// Ассеты по `localIdentifier`, включая скрытые и файлы общих альбомов.
    static func fetchAssets(withIDs ids: [String]) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared]
        return PHAsset.fetchAssets(withLocalIdentifiers: ids, options: options)
    }

    static func asset(withID id: String) -> PHAsset? {
        fetchAssets(withIDs: [id]).firstObject
    }

    /// Имя файла оригинала, как его показывает «Фото» в «Информации» (`IMG_1234.HEIC`); у парного видео
    /// Live Photo — его собственное (`IMG_1234.MOV`).
    static func originalFilename(of asset: PHAsset, type: PHAssetResourceType) -> String? {
        let resources = PHAssetResource.assetResources(for: asset)
        let preferred: [PHAssetResourceType] =
            switch type {
            case .video: [.video]
            case .pairedVideo: [.pairedVideo, .fullSizePairedVideo]
            default: [.photo, .alternatePhoto]
            }
        let resource = preferred.lazy.compactMap { type in resources.first { $0.type == type } }.first
        return (resource ?? resources.first)?.originalFilename
    }

    /// Отказ в системном диалоге — `deletionDeclined`, остальное — `deletionFailed`.
    static func deletionError(_ error: any Error) -> LibraryError {
        let nsError = error as NSError
        let isUserCancelled =
            (nsError.domain == PHPhotosError.errorDomain && nsError.code == PHPhotosError.Code.userCancelled.rawValue)
            || (nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError)
        return isUserCancelled ? .deletionDeclined : .deletionFailed(error.localizedDescription)
    }
}

/// Файл нового ассета.
private struct NewResource: Sendable {
    var type: PHAssetResourceType
    var fileURL: URL
    var filename: String?
}
