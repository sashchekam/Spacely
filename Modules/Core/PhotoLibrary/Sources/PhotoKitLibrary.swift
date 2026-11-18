import Foundation
import Photos
import SpacelyCore

/// Changes between launches are read from the persistent change history (`fetchPersistentChanges`, iOS 16+), while
/// `PHPhotoLibraryChangeObserver` only signals that it's time to reread it. This way first launch, relaunch and live
/// changes take the same path.
public struct PhotoKitLibrary: MediaLibrarySource {
    public var fileSizeProvider: FileSizeProvider
    public var tuning: CompressionTuning

    public init(fileSizeProvider: FileSizeProvider = .keyValueCoding, tuning: CompressionTuning = .default) {
        self.fileSizeProvider = fileSizeProvider
        self.tuning = tuning
    }

    public var canRead: Bool {
        LibraryAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite)).canRead
    }

    public func currentChangeToken() async -> Data? {
        Self.archive(PHPhotoLibrary.shared().currentChangeToken)
    }

    public func allAssetIDs() async -> [String] {
        autoreleasepool {
            let result = PHAsset.fetchAssets(with: Self.fetchOptions())
            var ids: [String] = []
            ids.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in
                ids.append(asset.localIdentifier)
            }
            return ids
        }
    }

    public func items(for ids: [String]) async -> [MediaItem] {
        guard !ids.isEmpty else { return [] }
        // PhotoKit creates many temporary objects: read the batch in one pool.
        return autoreleasepool {
            let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: Self.fetchOptions())
            var items: [MediaItem] = []
            items.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in
                let metadata = AssetMetadata(asset, fileSizeProvider: fileSizeProvider)
                if let item = MediaItem(metadata, tuning: tuning) {
                    items.append(item)
                }
            }
            return items
        }
    }

    public func changes(since token: Data) async throws -> LibraryChanges {
        guard let token = Self.unarchive(token) else { throw PhotoKitLibraryError.unreadableChangeToken }
        var ids = Set<String>()
        var latest = token
        for change in try PHPhotoLibrary.shared().fetchPersistentChanges(since: token) {
            let details = try change.changeDetails(for: .asset)
            ids.formUnion(details.insertedLocalIdentifiers)
            ids.formUnion(details.updatedLocalIdentifiers)
            ids.formUnion(details.deletedLocalIdentifiers)
            latest = change.changeToken
        }
        guard let data = Self.archive(latest) else { throw PhotoKitLibraryError.unreadableChangeToken }
        return LibraryChanges(assetIDs: ids, token: data)
    }

    public func changeNotifications() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let observer = ChangeObserver(continuation: continuation)
        PHPhotoLibrary.shared().register(observer)
        continuation.onTermination = { _ in
            PHPhotoLibrary.shared().unregisterChangeObserver(observer)
        }
        return stream
    }

    static func fetchOptions() -> PHFetchOptions {
        let options = PHFetchOptions()
        // The user's library and shared albums (the latter aren't fetched by default). Files synced from a computer via
        // Finder are skipped: they can't be modified or deleted.
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared]
        options.predicate = NSPredicate(
            format: "mediaType IN %@", [PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue])
        // Hidden files aren't scanned: the user hid them on purpose.
        options.includeHiddenAssets = false
        return options
    }

    static func archive(_ token: PHPersistentChangeToken) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }

    static func unarchive(_ data: Data) -> PHPersistentChangeToken? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: data)
    }
}

public enum PhotoKitLibraryError: Error, Equatable {
    case unreadableChangeToken
}

/// PhotoKit calls it on its own serial queue.
private final class ChangeObserver: NSObject, PHPhotoLibraryChangeObserver, Sendable {
    private let continuation: AsyncStream<Void>.Continuation

    init(continuation: AsyncStream<Void>.Continuation) {
        self.continuation = continuation
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        continuation.yield()
    }
}
