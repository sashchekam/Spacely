import Foundation
import SpacelyCore

/// Library source for the scanner.
///
/// The change token is opaque to the scanner: it's an archived `PHPersistentChangeToken` stored between launches to
/// process only the changes since last time.
public protocol MediaLibrarySource: Sendable {
    /// Doesn't trigger the system access prompt.
    var canRead: Bool { get }

    /// Saved before a full scan.
    func currentChangeToken() async -> Data?

    func allAssetIDs() async -> [String]

    /// Deleted and unavailable assets (hidden, outside limited access) are skipped.
    func items(for ids: [String]) async -> [MediaItem]

    /// Throws if the token is expired or unreadable; a full scan is needed then.
    func changes(since token: Data) async throws -> LibraryChanges

    /// The stream lives while it's being read; frequent signals are coalesced.
    func changeNotifications() -> AsyncStream<Void>
}

public struct LibraryChanges: Hashable, Sendable {
    /// Added, changed and deleted together: the scanner rereads each and removes whatever wasn't found from the cache.
    public var assetIDs: Set<String>
    public var token: Data

    public init(assetIDs: Set<String>, token: Data) {
        self.assetIDs = assetIDs
        self.token = token
    }
}
