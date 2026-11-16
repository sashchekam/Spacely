import Foundation

/// Что известно об исходном фото.
public struct PhotoSource: Hashable, Sendable {
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var fileSize: Int64
    public var format: PhotoFormat
    public var isScreenshot: Bool

    public init(pixelWidth: Int, pixelHeight: Int, fileSize: Int64, format: PhotoFormat, isScreenshot: Bool = false) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.fileSize = fileSize
        self.format = format
        self.isScreenshot = isScreenshot
    }

    public init(_ item: MediaItem) {
        self.init(
            pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight, fileSize: item.fileSize,
            format: item.photoFormat ?? .other, isScreenshot: item.traits.contains(.screenshot))
    }
}

/// Параметры кодирования фото в HEIC. Цветовой профиль, HDR-данные и EXIF сохраняются всегда.
public struct PhotoTarget: Hashable, Sendable {
    /// Качество HEIC, 0…1.
    public var quality: Double
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// RAW конвертируется в HEIC — нужно предупреждение «Возможности RAW-обработки будут потеряны».
    public var losesRAWCapabilities: Bool
    /// Скриншот: качество и разрешение подобраны так, чтобы текст оставался чётким.
    public var isScreenshot: Bool
}

extension PhotoSettings {
    /// Целевые параметры; `nil` — формат не сжимается (GIF) или у файла нет размера кадра.
    public func target(for source: PhotoSource) -> PhotoTarget? {
        guard source.format.isCompressible, source.pixelWidth > 0, source.pixelHeight > 0 else { return nil }
        if source.isScreenshot {
            return PhotoTarget(
                quality: max(quality, CompressionRules.screenshotMinimumQuality),
                pixelWidth: source.pixelWidth,
                pixelHeight: source.pixelHeight,
                losesRAWCapabilities: source.format == .raw,
                isScreenshot: true
            )
        }
        let long = max(source.pixelWidth, source.pixelHeight)
        let scale = maxLongSide.map { min(1, Double($0) / Double(long)) } ?? 1
        let width = scale < 1 ? max(1, Int((Double(source.pixelWidth) * scale).rounded())) : source.pixelWidth
        let height = scale < 1 ? max(1, Int((Double(source.pixelHeight) * scale).rounded())) : source.pixelHeight
        return PhotoTarget(
            quality: quality,
            pixelWidth: width,
            pixelHeight: height,
            losesRAWCapabilities: source.format == .raw,
            isScreenshot: false
        )
    }
}

extension PhotoTarget {
    /// Ожидаемый размер HEIC, байт: коэффициент байт на пиксель по типу снимка × число пикселей × поправка на качество.
    public func estimatedFileSize(tuning: CompressionTuning = .default) -> Int64 {
        let bytesPerPixel = isScreenshot ? tuning.screenshotBytesPerPixel : tuning.photoBytesPerPixel
        let qualityFactor = exp(tuning.qualitySizeExponent * (quality - tuning.referenceQuality))
        return Int64((Double(pixelWidth * pixelHeight) * bytesPerPixel * qualityFactor).rounded())
    }
}
