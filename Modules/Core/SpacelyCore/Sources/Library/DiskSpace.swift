import Foundation

extension CompressionRules {
    /// Запас свободного места сверх результата и загрузки: 500 МБ (десятичные единицы).
    ///
    /// Чтобы сжатие не забрало у системы и других приложений последнее место.
    public static let freeSpaceReserve: Int64 = 500_000_000

    /// Сколько свободного места нужно, чтобы обработать файл: прогноз результата + запас +
    /// размер оригинала, если его предстоит загрузить из iCloud.
    public static func requiredFreeSpace(estimatedResultSize: Int64, downloadSize: Int64 = 0) -> Int64 {
        max(0, estimatedResultSize) + freeSpaceReserve + max(0, downloadSize)
    }
}

/// Свободное место на устройстве.
///
/// Живая реализация читает `volumeAvailableCapacityForImportantUsage`: в него входит место, которое
/// система может освободить по запросу (кэши), — так считает и «Настройки → Хранилище». Required reason
/// API «Disk space» (E174.1) объявлен в `PrivacyInfo.xcprivacy`.
public struct DiskSpaceProvider: Sendable {
    /// Свободно, байт.
    public var availableCapacity: @Sendable () throws -> Int64

    public init(availableCapacity: @escaping @Sendable () throws -> Int64) {
        self.availableCapacity = availableCapacity
    }

    public static let live = DiskSpaceProvider {
        let values = try URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values.volumeAvailableCapacityForImportantUsage ?? 0
    }

    /// Всегда `bytes` — для тестов и превью.
    public static func fixed(_ bytes: Int64) -> Self {
        DiskSpaceProvider { bytes }
    }

    /// Хватит ли места на файл; иначе — `LibraryError.insufficientSpace`.
    ///
    /// - Parameters:
    ///   - estimatedResultSize: прогноз размера результата.
    ///   - downloadSize: размер оригинала, если его нужно загрузить из iCloud; иначе 0.
    public func ensureSpace(estimatedResultSize: Int64, downloadSize: Int64 = 0) throws {
        let required = CompressionRules.requiredFreeSpace(
            estimatedResultSize: estimatedResultSize, downloadSize: downloadSize)
        let available = try availableCapacity()
        guard available >= required else {
            throw LibraryError.insufficientSpace(required: required, available: available)
        }
    }
}
