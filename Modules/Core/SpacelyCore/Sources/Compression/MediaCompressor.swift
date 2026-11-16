import Foundation

/// Компрессор одного файла — общий протокол `PhotoCompressor` и `VideoCompressor`.
///
/// Вход — локальный файл оригинала (уже загруженный из iCloud) и настройки пачки, выход — временный файл
/// результата. Оригинал компрессор не меняет. Отмена — через отмену задачи: компрессор удаляет
/// недописанный файл и бросает `CancellationError`.
public protocol MediaCompressor: Sendable {
    /// Сжать файл.
    ///
    /// - Parameter progress: доля выполненной работы, 0…1. Вызывается с произвольного потока.
    func compress(
        _ input: CompressionInput,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome
}

/// Что сжать.
public struct CompressionInput: Hashable, Sendable {
    /// Локальный файл оригинала.
    public var fileURL: URL
    public var settings: CompressionSettings
    /// Признаки из галереи, которых нет в самом файле (скриншот).
    public var traits: MediaTraits

    public init(fileURL: URL, settings: CompressionSettings, traits: MediaTraits = []) {
        self.fileURL = fileURL
        self.settings = settings
        self.traits = traits
    }
}

/// Результат сжатия одного файла.
public enum CompressionOutcome: Hashable, Sendable {
    /// Готовый файл: его нужно записать в галерею, затем удалить.
    case compressed(CompressedFile)
    /// Результат не меньше 90% оригинала и уже удалён — файл помечается «Уже оптимален».
    case alreadyOptimal(originalSize: Int64, resultSize: Int64)
}

/// Сжатый файл во временной папке компрессора.
public struct CompressedFile: Hashable, Sendable {
    public var url: URL
    public var originalSize: Int64
    public var resultSize: Int64

    public init(url: URL, originalSize: Int64, resultSize: Int64) {
        self.url = url
        self.originalSize = originalSize
        self.resultSize = resultSize
    }

    public var savedBytes: Int64 { max(0, originalSize - resultSize) }
}

/// Почему файл не удалось сжать. Очередь показывает её в списке неудач и продолжает работу.
public enum CompressionError: Error, Hashable, Sendable {
    /// Файл не открывается, в нём нет кадра или видеодорожки.
    case unreadableSource
    /// Формат не сжимается (GIF и анимации).
    case unsupportedFormat
    /// Кодировщик не смог записать результат.
    case encodingFailed(String)
    /// Результат записан, но не прошёл проверку (не читается, другая длительность или размер кадра).
    case invalidResult(String)
}

/// Временная папка для результатов сжатия.
///
/// Файлы в ней живут от сжатия до записи в галерею; очередь чистит папку при запуске,
/// чтобы после прерывания не копились недописанные файлы.
public enum CompressionWorkspace {
    public static var defaultDirectory: URL {
        URL.temporaryDirectory.appending(path: "Compression", directoryHint: .isDirectory)
    }

    /// Новый путь для результата в `directory` (папка создаётся при необходимости).
    public static func makeOutputURL(in directory: URL, pathExtension: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "\(UUID().uuidString).\(pathExtension)")
    }

    /// Размер файла на диске, байт.
    public static func fileSize(of url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else { throw CompressionError.unreadableSource }
        return Int64(size)
    }

    /// Удалить файл, если он есть (недописанный результат после ошибки или отмены).
    public static func removeItem(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
