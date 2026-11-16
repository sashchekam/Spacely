import Foundation
import ImageIO
import SpacelyCore
import UniformTypeIdentifiers

/// Сжатие фото в HEIC через ImageIO.
///
/// `CGImageDestinationAddImageFromSource` переносит из исходника метаданные (EXIF, TIFF, GPS, ориентацию),
/// цветовой профиль (Display P3) и — с `kCGImageDestinationPreserveGainMap` — HDR gain map, масштабируя её
/// вместе с кадром. Пиксели не поворачиваются: ориентация остаётся в метаданных, как у оригинала.
/// RAW (DNG, ProRAW) ImageIO проявляет с настройками по умолчанию.
public struct PhotoCompressor: MediaCompressor {
    /// Куда писать результаты.
    public var outputDirectory: URL

    public init(outputDirectory: URL = CompressionWorkspace.defaultDirectory) {
        self.outputDirectory = outputDirectory
    }

    public func compress(
        _ input: CompressionInput,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome {
        try Task.checkCancellation()
        progress(0)
        let outputURL = try CompressionWorkspace.makeOutputURL(in: outputDirectory, pathExtension: "heic")
        do {
            // Кодирование занимает до секунды на 48 Мп и не прерывается — уводим его с кооперативного пула.
            let outcome = try await Self.run { try Self.compress(input, to: outputURL) }
            try Task.checkCancellation()
            progress(1)
            return outcome
        } catch {
            CompressionWorkspace.removeItem(at: outputURL)
            throw error
        }
    }
}

// MARK: - Кодирование

extension PhotoCompressor {
    /// Синхронная часть: чтение, кодирование, проверка, правило 90%.
    static func compress(_ input: CompressionInput, to outputURL: URL) throws -> CompressionOutcome {
        try autoreleasepool {
            let originalSize = try CompressionWorkspace.fileSize(of: input.fileURL)
            let options = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(input.fileURL as CFURL, options),
                CGImageSourceGetCount(source) > 0,
                let info = SourceInfo(source)
            else { throw CompressionError.unreadableSource }

            let photoSource = PhotoSource(
                pixelWidth: info.pixelWidth, pixelHeight: info.pixelHeight, fileSize: originalSize,
                format: info.format, isScreenshot: input.traits.contains(.screenshot))
            guard let target = input.settings.photo.target(for: photoSource) else {
                throw CompressionError.unsupportedFormat
            }

            try encode(
                source, to: outputURL, target: target, sourceLongSide: info.longSide,
                removesLocation: input.settings.removesLocation)
            try verify(outputURL, target: target, removesLocation: input.settings.removesLocation)

            let resultSize = try CompressionWorkspace.fileSize(of: outputURL)
            guard CompressionRules.isResultAccepted(originalSize: originalSize, resultSize: resultSize) else {
                CompressionWorkspace.removeItem(at: outputURL)
                return .alreadyOptimal(originalSize: originalSize, resultSize: resultSize)
            }
            return .compressed(CompressedFile(url: outputURL, originalSize: originalSize, resultSize: resultSize))
        }
    }

    static func encode(
        _ source: CGImageSource,
        to outputURL: URL,
        target: PhotoTarget,
        sourceLongSide: Int,
        removesLocation: Bool
    ) throws {
        guard
            let destination = CGImageDestinationCreateWithURL(
                outputURL as CFURL, UTType.heic.identifier as CFString, 1, nil)
        else { throw CompressionError.encodingFailed("HEIC-кодировщик недоступен") }

        var options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: target.quality,
            kCGImageDestinationPreserveGainMap: true,
        ]
        let targetLongSide = max(target.pixelWidth, target.pixelHeight)
        if targetLongSide < sourceLongSide {
            options[kCGImageDestinationImageMaxPixelSize] = targetLongSide
        }
        if removesLocation {
            // kCFNull удаляет свойство, унаследованное от исходника.
            options[kCGImagePropertyGPSDictionary] = kCFNull
        }
        CGImageDestinationAddImageFromSource(destination, source, 0, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw CompressionError.encodingFailed("Не удалось записать HEIC")
        }
    }

    /// Результат читается, это HEIC нужного размера, геолокация удалена, если просили.
    static func verify(_ url: URL, target: PhotoTarget, removesLocation: Bool) throws {
        guard let result = CGImageSourceCreateWithURL(url as CFURL, nil),
            CGImageSourceGetCount(result) > 0,
            CGImageSourceGetType(result).map({ UTType($0 as String) == .heic }) == true,
            let info = SourceInfo(result)
        else { throw CompressionError.invalidResult("Результат не читается как HEIC") }

        // ImageIO округляет стороны при масштабе по-своему: допускаем пару пикселей.
        func matches(_ actual: Int, _ expected: Int) -> Bool {
            abs(actual - expected) <= max(2, expected / 100)
        }
        let expectedLong = max(target.pixelWidth, target.pixelHeight)
        let expectedShort = min(target.pixelWidth, target.pixelHeight)
        guard matches(info.longSide, expectedLong), matches(info.shortSide, expectedShort) else {
            throw CompressionError.invalidResult(
                "Размер кадра \(info.pixelWidth)×\(info.pixelHeight) вместо \(target.pixelWidth)×\(target.pixelHeight)")
        }
        if removesLocation, info.hasLocation {
            throw CompressionError.invalidResult("Геолокация не удалена")
        }
    }

    /// Выполнить синхронную работу на глобальной очереди, не занимая поток кооперативного пула.
    static func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try work() })
            }
        }
    }
}

/// Нужные компрессору свойства первого кадра.
struct SourceInfo {
    /// Стороны в пикселях как записаны в файле (до применения ориентации).
    var pixelWidth: Int
    var pixelHeight: Int
    var format: PhotoFormat
    var hasLocation: Bool

    init?(_ source: CGImageSource) {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
            let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
            width > 0, height > 0
        else { return nil }
        pixelWidth = width
        pixelHeight = height
        format = CGImageSourceGetType(source).map { PhotoFormat(uniformTypeIdentifier: $0 as String) } ?? .other
        hasLocation = properties[kCGImagePropertyGPSDictionary] != nil
    }

    var longSide: Int { max(pixelWidth, pixelHeight) }
    var shortSide: Int { min(pixelWidth, pixelHeight) }
}
