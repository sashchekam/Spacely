import Dependencies
import DependenciesMacros
import Foundation

public struct DeviceStorage: Hashable, Sendable {
    public var totalCapacity: Int64
    /// Includes space the system frees on demand (as in Settings → Storage).
    public var availableCapacity: Int64

    public init(totalCapacity: Int64, availableCapacity: Int64) {
        self.totalCapacity = max(0, totalCapacity)
        self.availableCapacity = min(max(0, availableCapacity), self.totalCapacity)
    }

    public var usedCapacity: Int64 { totalCapacity - availableCapacity }
}

@DependencyClient
public struct DeviceStorageClient: Sendable {
    public var current: @Sendable () async throws -> DeviceStorage
}

extension DeviceStorageClient: TestDependencyKey {
    public static let testValue = DeviceStorageClient()

    /// A 128 GB iPhone with 16 GB free, as in the designs.
    public static let previewValue = DeviceStorageClient(
        current: { DeviceStorage(totalCapacity: 128_000_000_000, availableCapacity: 16_000_000_000) }
    )

    public static let live = DeviceStorageClient(current: { try DeviceStorage.current() })
}

extension DeviceStorage {
    /// The home volume's `volumeTotalCapacity` and `volumeAvailableCapacityForImportantUsage` (the "Disk space"
    /// required reason API is declared in the app's and widgets' `PrivacyInfo.xcprivacy`). Widgets call it directly,
    /// without the dependency client.
    public static func current() throws -> DeviceStorage {
        let values = try URL.homeDirectory.resourceValues(forKeys: [
            .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ])
        return DeviceStorage(
            totalCapacity: Int64(values.volumeTotalCapacity ?? 0),
            availableCapacity: values.volumeAvailableCapacityForImportantUsage ?? 0
        )
    }
}

extension DependencyValues {
    public var deviceStorage: DeviceStorageClient {
        get { self[DeviceStorageClient.self] }
        set { self[DeviceStorageClient.self] = newValue }
    }
}
