import Foundation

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

    /// The library item's still; a Live Photo's paired video isn't included.
    public init(_ item: MediaItem) {
        self.init(
            pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight, fileSize: item.primaryFileSize,
            format: item.photoFormat ?? .other, isScreenshot: item.traits.contains(.screenshot))
    }
}

/// HEIC encoding parameters. The color profile, HDR data and EXIF are always preserved.
public struct PhotoTarget: Hashable, Sendable {
    /// 0…1.
    public var quality: Double
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// RAW is converted to HEIC, which requires the "RAW editing capabilities will be lost" warning.
    public var losesRAWCapabilities: Bool
    /// Quality and resolution are chosen so that text stays sharp.
    public var isScreenshot: Bool
}

extension PhotoSettings {
    /// `nil` if the format isn't compressible (GIF) or the file has no frame size.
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
    /// Original size × the format's share × quality and resolution corrections, bytes.
    ///
    /// May exceed the original (higher-quality HEIC); `SavingsEstimate` caps it.
    public func estimatedFileSize(from source: PhotoSource, tuning: CompressionTuning = .default) -> Int64 {
        let ratio = tuning.photoSizeRatio[source.format] ?? 1
        let qualityFactor = exp(tuning.qualitySizeExponent * (quality - tuning.referenceQuality))
        let sourcePixels = Double(source.pixelWidth * source.pixelHeight)
        let pixelRatio = sourcePixels > 0 ? Double(pixelWidth * pixelHeight) / sourcePixels : 1
        let resolutionFactor = pow(min(pixelRatio, 1), tuning.photoResolutionExponent)
        return Int64((Double(source.fileSize) * ratio * qualityFactor * resolutionFactor).rounded())
    }
}
