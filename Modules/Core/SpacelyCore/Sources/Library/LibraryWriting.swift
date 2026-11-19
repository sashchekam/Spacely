import Foundation

/// Copies an original into a temporary directory as compressor input.
///
/// Takes the current version: an edited file comes with its edits, which get baked into the result (see
/// `MediaTraits.edited`).
public protocol OriginalLoader: Sendable {
    /// The caller owns the copies and must delete them after compression (`LoadedOriginal.fileURLs`).
    /// Cancel by cancelling the task.
    ///
    /// - Parameters:
    ///   - allowsDownload: `false` throws `LibraryError.downloadRequired` without downloading if the original isn't
    ///     on the device. This tells the queue to check space for the download first.
    ///   - includesPairedVideo: for a Live Photo, also copy the current paired video.
    ///   - progress: iCloud download share, 0…1; may not be called for local files. Called from any thread.
    func loadOriginal(
        of assetID: String,
        into directory: URL,
        allowsDownload: Bool,
        includesPairedVideo: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> LoadedOriginal
}

public struct LoadedOriginal: Hashable, Sendable {
    public var fileURL: URL
    /// `nil` if not requested or the current version has none (Live turned off in an edit).
    public var pairedVideoURL: URL?
    /// How Photos assembles the video from the file (slow motion).
    public var timeline: VideoTimeline?

    public init(fileURL: URL, pairedVideoURL: URL? = nil, timeline: VideoTimeline? = nil) {
        self.fileURL = fileURL
        self.pairedVideoURL = pairedVideoURL
        self.timeline = timeline
    }

    public var fileURLs: [URL] { [fileURL] + (pairedVideoURL.map { [$0] } ?? []) }
}

public protocol MediaLibraryWriter: Sendable {
    /// Saves the compressed file as a new asset and transfers the original's metadata in one `performChanges`. The
    /// original isn't modified; on success the result file is moved into the library.
    ///
    /// - Returns: the new asset's `localIdentifier`.
    func save(_ request: SaveRequest) async throws -> String

    /// One system confirmation for all; missing assets are skipped. Throws `LibraryError.deletionDeclined` without
    /// deleting anything if the user declines.
    @discardableResult
    func deleteAssets(withIDs ids: [String]) async throws -> Int
}

public struct SaveRequest: Hashable, Sendable {
    public var fileURL: URL
    /// Saved with the still as one asset.
    public var pairedVideoURL: URL?
    public var kind: MediaKind
    /// Metadata is transferred from it.
    public var originalAssetID: String
    public var removesLocation: Bool

    public init(
        fileURL: URL, pairedVideoURL: URL? = nil, kind: MediaKind, originalAssetID: String,
        removesLocation: Bool = false
    ) {
        self.fileURL = fileURL
        self.pairedVideoURL = pairedVideoURL
        self.kind = kind
        self.originalAssetID = originalAssetID
        self.removesLocation = removesLocation
    }
}

/// The queue shows them in the failures list and keeps going.
public enum LibraryError: Error, Hashable, Sendable {
    /// Deleted or outside limited access.
    case assetNotFound
    /// iCloud-only, and downloading isn't allowed (`allowsDownload: false`).
    case downloadRequired
    /// No network, iCloud error, unsupported format.
    case loadFailed(String)
    /// Bytes.
    case insufficientSpace(required: Int64, available: Int64)
    case saveFailed(String)
    case deletionDeclined
    case deletionFailed(String)
}
