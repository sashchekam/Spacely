import Foundation
import Photos
import SpacelyCore

/// Снимок метаданных `PHAsset` и его ресурсов в виде простых значений.
///
/// Отделяет чтение PhotoKit от правил преобразования в `MediaItem`: `PHAsset` нельзя создать в тестах,
/// а `AssetMetadata` — можно.
struct AssetMetadata: Sendable {
    struct Resource: Hashable, Sendable {
        var type: PHAssetResourceType
        var uniformTypeIdentifier: String
        /// `nil` — `FileSizeProvider` не смог прочитать размер.
        var fileSize: Int64?
    }

    var localIdentifier: String
    var mediaType: PHAssetMediaType
    var mediaSubtypes: PHAssetMediaSubtype
    var sourceType: PHAssetSourceType
    var pixelWidth: Int
    var pixelHeight: Int
    var duration: TimeInterval
    var creationDate: Date?
    var resources: [Resource]
}

extension AssetMetadata {
    /// Читает метаданные ассета. Самое долгое здесь — `PHAssetResource.assetResources(for:)`.
    init(_ asset: PHAsset, fileSizeProvider: FileSizeProvider) {
        self.init(
            localIdentifier: asset.localIdentifier,
            mediaType: asset.mediaType,
            mediaSubtypes: asset.mediaSubtypes,
            sourceType: asset.sourceType,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            duration: asset.duration,
            creationDate: asset.creationDate,
            resources: PHAssetResource.assetResources(for: asset).map { resource in
                Resource(
                    type: resource.type,
                    uniformTypeIdentifier: resource.uniformTypeIdentifier,
                    fileSize: fileSizeProvider.fileSize(of: resource)
                )
            }
        )
    }

    /// Основной ресурс — оригинал фото или видео. Его размер и формат определяют категорию и прогноз.
    ///
    /// У отредактированного ассета есть и оригинал, и отрисованная версия (`fullSize…`); оригинал важнее:
    /// по нему видно, например, что снимок — ProRAW. Парное видео Live Photo — `pairedVideoResource`.
    var primaryResource: Resource? {
        let preferred: [PHAssetResourceType] =
            switch mediaType {
            case .video: [.video, .fullSizeVideo]
            default: [.photo, .alternatePhoto, .fullSizePhoto]
            }
        for type in preferred {
            if let resource = resources.first(where: { $0.type == type }) {
                return resource
            }
        }
        return resources.first
    }

    /// Парное видео Live Photo (оригинал, без правок).
    var pairedVideoResource: Resource? {
        guard mediaType == .image else { return nil }
        return resources.first { $0.type == .pairedVideo }
    }

    /// Признаки, которые видны по метаданным. HDR сканер не определяет: для этого нужно читать дорожки
    /// видео, а на прогноз экономии HDR не влияет — его определяет компрессор (этап 3).
    var traits: MediaTraits {
        var traits: MediaTraits = []
        let subtypeTraits: [(PHAssetMediaSubtype, MediaTraits)] = [
            (.photoScreenshot, .screenshot),
            (.photoLive, .livePhoto),
            (.videoHighFrameRate, .slowMotion),
            (.videoCinematic, .cinematic),
            (.spatialMedia, .spatial),
        ]
        for (subtype, trait) in subtypeTraits where mediaSubtypes.contains(subtype) {
            traits.insert(trait)
        }
        if sourceType.contains(.typeCloudShared) {
            traits.insert(.sharedAlbum)
        }
        // Правки в «Фото» хранятся рядом с оригиналом: данные правки и отрисованная версия.
        let editedTypes: Set<PHAssetResourceType> = [.adjustmentData, .fullSizePhoto, .fullSizeVideo]
        if resources.contains(where: { editedTypes.contains($0.type) }) {
            traits.insert(.edited)
        }
        return traits
    }
}

extension MediaItem {
    /// `nil` — ассет не фото и не видео (аудио, неизвестный тип).
    init?(_ metadata: AssetMetadata, tuning: CompressionTuning = .default) {
        let kind: MediaKind
        switch metadata.mediaType {
        case .image: kind = .photo
        case .video: kind = .video
        default: return nil
        }
        let primary = metadata.primaryResource
        let photoFormat =
            kind == .photo ? PhotoFormat(uniformTypeIdentifier: primary?.uniformTypeIdentifier ?? "") : nil
        let duration = kind == .video ? metadata.duration : 0

        var fileSize = primary?.fileSize ?? 0
        let isEstimated = fileSize <= 0
        if isEstimated {
            fileSize =
                tuning.estimatedOriginalSize(
                    kind: kind,
                    photoFormat: photoFormat,
                    pixelWidth: metadata.pixelWidth,
                    pixelHeight: metadata.pixelHeight,
                    duration: duration
                ) ?? 0
        }

        // Размер парного видео без KVC не оценить (длительность Live Photo неизвестна) — тогда он не учитывается.
        let pairedVideoSize = metadata.pairedVideoResource?.fileSize ?? 0

        self.init(
            id: metadata.localIdentifier,
            kind: kind,
            photoFormat: photoFormat,
            pixelWidth: metadata.pixelWidth,
            pixelHeight: metadata.pixelHeight,
            duration: duration,
            fileSize: fileSize + pairedVideoSize,
            pairedVideoSize: pairedVideoSize,
            isFileSizeEstimated: isEstimated,
            creationDate: metadata.creationDate,
            traits: metadata.traits
        )
    }
}
