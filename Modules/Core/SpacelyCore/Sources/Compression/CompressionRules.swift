import Foundation

/// Hard rules from the spec. Calibrated coefficients live in `CompressionTuning`.
public enum CompressionRules {
    /// Decimal units, as in Settings → Storage.
    public static let largeVideoThreshold: Int64 = 500_000_000

    /// Below 20% expected savings the file is labeled "Not worth compressing" and isn't selected by default.
    public static let minimumWorthwhileSavings = 0.2

    /// Otherwise the result is discarded ("Already optimal").
    public static let maximumResultRatio = 0.9

    /// Screenshots keep quality ≥ 0.8 and the original resolution so text stays sharp.
    public static let screenshotMinimumQuality = 0.8

    /// As many as can be selected in the list and in `PhotosPicker`. A batch of 10 large videos already takes tens of
    /// minutes.
    public static let maxBatchSize = 10

    /// The 90% rule.
    public static func isResultAccepted(originalSize: Int64, resultSize: Int64) -> Bool {
        guard originalSize > 0, resultSize > 0 else { return false }
        return Double(resultSize) < Double(originalSize) * maximumResultRatio
    }
}

/// Coefficients refined by calibration on a media test set.
///
/// All estimates and bitrate selection read them from here, so calibration only changes `default`.
public struct CompressionTuning: Hashable, Sendable {
    /// Source audio bitrate when unknown (the scanner doesn't read tracks), bit/s.
    public var assumedSourceAudioBitrate: Int
    /// How much more bitrate H.264 needs than HEVC for the same quality.
    public var h264BitrateMultiplier: Double
    /// Bitrate ∝ (pixel count)^k: the bitrate drops slower than the frame area.
    public var bitrateResolutionExponent: Double
    /// HEIC size at `referenceQuality` in the original resolution, as a share of the original size per format.
    ///
    /// The original size already reflects the shot's complexity (noise, details, smooth background), so the share is
    /// more stable than bytes per pixel: on the calibration set the JPEG share varies 0.3…0.5, bytes per pixel 5×.
    public var photoSizeRatio: [PhotoFormat: Double]
    public var referenceQuality: Double
    /// HEIC size grows as e^(k · (quality − referenceQuality)).
    public var qualitySizeExponent: Double
    /// HEIC size ∝ (pixel count)^k: a downscaled frame has more detail per pixel, so the size drops slower than the
    /// area.
    public var photoResolutionExponent: Double
    /// Fallback original size estimate (KVC `fileSize` unavailable): iPhone 1080p HEVC 30 fps video bitrate, bit/s.
    /// Scaled to other frame sizes via `bitrateResolutionExponent`.
    public var fallbackVideoBitrate: Int
    /// Fallback original size estimate.
    public var fallbackPhotoBytesPerPixel: [PhotoFormat: Double]
    /// Live Photo paired video (the scanner only knows its size): duration, s.
    public var livePhotoVideoDuration: Double
    /// Live Photo paired video: long side, px.
    public var livePhotoVideoLongSide: Int
    /// Live Photo paired video: frame rate.
    public var livePhotoVideoFrameRate: Double

    public init(
        assumedSourceAudioBitrate: Int = 160_000,
        h264BitrateMultiplier: Double = 1.5,
        bitrateResolutionExponent: Double = 0.75,
        // Preliminary, calibrated on 8 photos (2026-11-16): JPEG is the median of 5 files, HEIC one iPhone shot, PNG
        // two screenshots. RAW and others are pre-calibration guesses.
        photoSizeRatio: [PhotoFormat: Double] = [
            .heic: 0.87, .jpeg: 0.41, .png: 0.15, .raw: 0.12, .gif: 1, .other: 0.3,
        ],
        referenceQuality: Double = 0.7,
        qualitySizeExponent: Double = 2.5,
        photoResolutionExponent: Double = 0.75,
        // Settings → Camera → Record Video: 1080p30 is 60 MB, 4K30 is 170 MB per minute.
        fallbackVideoBitrate: Int = 8_000_000,
        // HEIC 12 MP ≈ 2.4 MB, JPEG 12 MP ≈ 4 MB, PNG screenshot ≈ 2 MB, ProRAW 48 MP ≈ 75 MB.
        fallbackPhotoBytesPerPixel: [PhotoFormat: Double] = [
            .heic: 0.2, .jpeg: 0.35, .png: 0.6, .raw: 1.6, .gif: 0.5, .other: 0.5,
        ],
        // iPhone Live Photo: ≈3 s, 1440 × 1080 (1920 × 1440 on 48 MP cameras), 30 fps. Not yet calibrated on a device.
        livePhotoVideoDuration: Double = 3,
        livePhotoVideoLongSide: Int = 1440,
        livePhotoVideoFrameRate: Double = 30
    ) {
        self.assumedSourceAudioBitrate = assumedSourceAudioBitrate
        self.h264BitrateMultiplier = h264BitrateMultiplier
        self.bitrateResolutionExponent = bitrateResolutionExponent
        self.photoSizeRatio = photoSizeRatio
        self.referenceQuality = referenceQuality
        self.qualitySizeExponent = qualitySizeExponent
        self.photoResolutionExponent = photoResolutionExponent
        self.fallbackVideoBitrate = fallbackVideoBitrate
        self.fallbackPhotoBytesPerPixel = fallbackPhotoBytesPerPixel
        self.livePhotoVideoDuration = livePhotoVideoDuration
        self.livePhotoVideoLongSide = livePhotoVideoLongSide
        self.livePhotoVideoFrameRate = livePhotoVideoFrameRate
    }

    public static let `default` = CompressionTuning()
}
