import CoreLocation
import Foundation
import Photos

/// Original metadata transferred to the new asset (spec: "What is transferred to the new asset").
///
/// | Data | Transferred |
/// | --- | --- |
/// | Capture date | yes, otherwise the file ends up at the end of the library |
/// | Location | yes, unless "Remove location" is on |
/// | Favorite, hidden | yes |
/// | Regular albums | yes, `PHAssetCollectionChangeRequest` |
/// | Shared albums | no, there's no API; their files are excluded by default |
/// | People, captions, faces | no, Photos recognizes faces again |
/// | EXIF | inside the file, carried over by the compressors |
///
/// Date and location come from Photos, not from the file: the user may have edited them in Info.
struct TransferredMetadata: @unchecked Sendable {
    var creationDate: Date?
    /// `CLLocation` is immutable, hence `@unchecked Sendable`.
    var location: CLLocation?
    var isFavorite: Bool
    var isHidden: Bool
    var albumIDs: [String]

    struct Album: Hashable {
        var id: String
        /// Created by the user (`.albumRegular`), not synced from a computer, shared, etc.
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
        // Shared and synced albums can't be added to: PhotoKit throws an exception.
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

    /// Albums are added separately: they need a placeholder.
    func apply(to request: PHAssetChangeRequest) {
        if let creationDate {
            request.creationDate = creationDate
        }
        // Write nil as well: the location comes from Photos, not from the file.
        request.location = location
        request.isFavorite = isFavorite
        request.isHidden = isHidden
    }
}

/// The original's name with the result's extension, for Info in Photos: `IMG_1234.JPG` → `IMG_1234.HEIC`. The extension
/// case follows the original.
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
