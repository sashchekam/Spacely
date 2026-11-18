import Foundation

/// Always shown with "≈" in the UI.
public struct SavingsEstimate: Hashable, Codable, Sendable {
    public var originalSize: Int64
    /// Never larger than the original.
    public var estimatedSize: Int64

    public init(originalSize: Int64, estimatedSize: Int64) {
        self.originalSize = max(0, originalSize)
        self.estimatedSize = min(max(0, estimatedSize), self.originalSize)
    }

    public var savedBytes: Int64 { originalSize - estimatedSize }

    /// 0…1.
    public var savedFraction: Double {
        originalSize > 0 ? Double(savedBytes) / Double(originalSize) : 0
    }

    /// `false` means "Not worth compressing" (savings below 20%).
    public var isWorthCompressing: Bool {
        savedFraction >= CompressionRules.minimumWorthwhileSavings
    }
}

/// Estimates savings from metadata, without PhotoKit or reading the files.
///
/// Video: target bitrate × duration. Photo: the original size share per format, corrected for the result's quality and
/// resolution. Live Photo: the still as a photo, the paired video as a video (`VideoSource(pairedVideoOf:)`); with
/// "Keep Live Photos" off the video isn't kept at all.
public struct SavingsEstimator: Hashable, Sendable {
    public var settings: CompressionSettings
    public var tuning: CompressionTuning

    public init(settings: CompressionSettings = CompressionSettings(), tuning: CompressionTuning = .default) {
        self.settings = settings
        self.tuning = tuning
    }

    /// `nil` if the file isn't compressible (GIF, no duration or frame size).
    public func estimate(for item: MediaItem) -> SavingsEstimate? {
        guard item.fileSize > 0 else { return nil }
        let estimatedSize: Int64
        switch item.kind {
        case .video:
            guard let target = settings.video.target(for: VideoSource(item), tuning: tuning) else { return nil }
            estimatedSize = target.estimatedFileSize
        case .photo:
            let source = PhotoSource(item)
            guard let target = settings.photo.target(for: source) else { return nil }
            estimatedSize = target.estimatedFileSize(from: source, tuning: tuning) + pairedVideoEstimate(for: item)
        }
        return SavingsEstimate(originalSize: item.fileSize, estimatedSize: estimatedSize)
    }

    /// Never larger than the original.
    private func pairedVideoEstimate(for item: MediaItem) -> Int64 {
        guard settings.keepsLivePhotos, let source = VideoSource(pairedVideoOf: item, tuning: tuning) else { return 0 }
        guard let target = settings.video.target(for: source, tuning: tuning) else { return item.pairedVideoSize }
        return min(target.estimatedFileSize, item.pairedVideoSize)
    }
}
