import Foundation

extension CompressionRules {
    /// Free space kept on top of the result and the download (decimal units), so compression doesn't take the last
    /// bytes from the system and other apps.
    public static let freeSpaceReserve: Int64 = 500_000_000

    /// Estimated result + reserve + the original's size if it has to be downloaded from iCloud.
    public static func requiredFreeSpace(estimatedResultSize: Int64, downloadSize: Int64 = 0) -> Int64 {
        max(0, estimatedResultSize) + freeSpaceReserve + max(0, downloadSize)
    }
}

/// The live implementation reads `volumeAvailableCapacityForImportantUsage`, which includes space the system can free
/// on demand (caches), as Settings → Storage does. The "Disk space" required reason API (E174.1) is declared in
/// `PrivacyInfo.xcprivacy`.
public struct DiskSpaceProvider: Sendable {
    /// Bytes.
    public var availableCapacity: @Sendable () throws -> Int64

    public init(availableCapacity: @escaping @Sendable () throws -> Int64) {
        self.availableCapacity = availableCapacity
    }

    public static let live = DiskSpaceProvider {
        let values = try URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values.volumeAvailableCapacityForImportantUsage ?? 0
    }

    public static func fixed(_ bytes: Int64) -> Self {
        DiskSpaceProvider { bytes }
    }

    /// Throws `LibraryError.insufficientSpace` if there isn't enough.
    ///
    /// - Parameter downloadSize: the original's size if it has to be downloaded from iCloud, otherwise 0.
    public func ensureSpace(estimatedResultSize: Int64, downloadSize: Int64 = 0) throws {
        let required = CompressionRules.requiredFreeSpace(
            estimatedResultSize: estimatedResultSize, downloadSize: downloadSize)
        let available = try availableCapacity()
        guard available >= required else {
            throw LibraryError.insufficientSpace(required: required, available: available)
        }
    }
}
