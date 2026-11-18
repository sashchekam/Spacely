import Dependencies
import DependenciesMacros
import Foundation

/// Хранилище устройства для индикатора на обзоре: «Занято 112 из 128 ГБ · свободно 16 ГБ».
public struct DeviceStorage: Hashable, Sendable {
    public var totalCapacity: Int64
    /// Свободно с учётом места, которое система освободит по запросу (как в «Настройки → Хранилище»).
    public var availableCapacity: Int64

    public init(totalCapacity: Int64, availableCapacity: Int64) {
        self.totalCapacity = max(0, totalCapacity)
        self.availableCapacity = min(max(0, availableCapacity), self.totalCapacity)
    }

    public var usedCapacity: Int64 { totalCapacity - availableCapacity }
}

/// Объём и свободное место на устройстве. Живая реализация — `DeviceStorageClient.live`.
@DependencyClient
public struct DeviceStorageClient: Sendable {
    public var current: @Sendable () async throws -> DeviceStorage
}

extension DeviceStorageClient: TestDependencyKey {
    public static let testValue = DeviceStorageClient()

    /// iPhone на 128 ГБ, свободно 16 ГБ — как в макетах.
    public static let previewValue = DeviceStorageClient(
        current: { DeviceStorage(totalCapacity: 128_000_000_000, availableCapacity: 16_000_000_000) }
    )

    public static let live = DeviceStorageClient(current: { try DeviceStorage.current() })
}

extension DeviceStorage {
    /// `volumeTotalCapacity` и `volumeAvailableCapacityForImportantUsage` тома с домашней папкой
    /// (required reason API «Disk space» объявлен в `PrivacyInfo.xcprivacy` приложения и виджетов).
    /// Виджеты читают его сами — без клиента зависимостей.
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
