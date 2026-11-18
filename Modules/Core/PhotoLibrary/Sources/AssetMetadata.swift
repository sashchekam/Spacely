import Foundation
import Photos
import SpacelyCore

/// A plain-value snapshot of `PHAsset` and its resources.
///
/// Separates reading PhotoKit from the `MediaItem` mapping rules: `PHAsset` can't be created in tests, `AssetMetadata`
/// can.
struct AssetMetadata: Sendable {
    struct Resource: Hashable, Sendable {
        var type: PHAssetResourceType
        var uniformTypeIdentifier: String
        /// `nil` if `FileSizeProvider` couldn't read the size.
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
    /// `PHAssetResource.assetResources(for:)` is the slowest part.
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

    /// The original photo or video; its size and format determine the category and the estimate.
    ///
    /// An edited asset has both the original and a rendered version (`fullSize…`); the original matters more: it shows,
    /// for example, that the photo is ProRAW.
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

    /// The original, without edits.
    var pairedVideoResource: Resource? {
        guard mediaType == .image else { return nil }
        return resources.first { $0.type == .pairedVideo }
    }

    /// HDR isn't detected here: that requires reading video tracks and doesn't affect the savings estimate; the
    /// compressor detects it.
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
        // Photos stores edits next to the original: adjustment data and the rendered version.
        let editedTypes: Set<PHAssetResourceType> = [.adjustmentData, .fullSizePhoto, .fullSizeVideo]
        if resources.contains(where: { editedTypes.contains($0.type) }) {
            traits.insert(.edited)
        }
        return traits
    }
}

extension MediaItem {
    /// `nil` for assets that are neither photo nor video (audio, unknown type).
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

        // Without KVC the paired video size can't be estimated (the Live Photo duration is unknown), so it isn't
        // counted.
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
