import Foundation
import Photos

/// Asset resource size without downloading the file.
///
/// There's no public API for this: the main way is the undocumented `fileSize` KVC key on `PHAssetResource` (known even
/// for iCloud-only files). If the key disappears or has to be removed after App Review, the provider returns `nil` and
/// `MediaItem` falls back to an estimate from duration, resolution and type
/// (`CompressionTuning.estimatedOriginalSize`).
public struct FileSizeProvider: Sendable {
    private let read: @Sendable (PHAssetResource) -> Int64?

    public init(read: @escaping @Sendable (PHAssetResource) -> Int64?) {
        self.read = read
    }

    public func fileSize(of resource: PHAssetResource) -> Int64? {
        read(resource).flatMap { $0 > 0 ? $0 : nil }
    }

    /// The property is checked beforehand: accessing a missing key throws `NSUnknownKeyException` and crashes the app.
    public static let keyValueCoding = FileSizeProvider { resource in
        guard resource.responds(to: NSSelectorFromString("fileSize")) else { return nil }
        return (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value
    }

    /// Always unknown, to test the fallback estimate.
    public static let unavailable = FileSizeProvider { _ in nil }
}
