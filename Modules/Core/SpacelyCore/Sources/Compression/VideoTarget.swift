import Foundation

/// The scanner only knows size, duration and resolution; the compressor adds track data from `AVAsset`.
public struct VideoSource: Hashable, Sendable {
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var duration: TimeInterval
    public var fileSize: Int64
    public var frameRate: Double?
    /// bit/s; `nil` is estimated from the file size.
    public var videoBitrate: Int?
    /// bit/s; `nil` if unknown, 0 if there's no audio.
    public var audioBitrate: Int?
    public var isHDR: Bool

    public init(
        pixelWidth: Int,
        pixelHeight: Int,
        duration: TimeInterval,
        fileSize: Int64,
        frameRate: Double? = nil,
        videoBitrate: Int? = nil,
        audioBitrate: Int? = nil,
        isHDR: Bool = false
    ) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.fileSize = fileSize
        self.frameRate = frameRate
        self.videoBitrate = videoBitrate
        self.audioBitrate = audioBitrate
        self.isHDR = isHDR
    }

    public init(_ item: MediaItem) {
        self.init(
            pixelWidth: item.pixelWidth, pixelHeight: item.pixelHeight, duration: item.duration,
            fileSize: item.fileSize, isHDR: item.traits.contains(.hdr))
    }

    /// A Live Photo's paired video. The scanner only knows its size: duration, long side and frame rate are typical
    /// iPhone values (`CompressionTuning`), the aspect ratio matches the still. `nil` if the file has no paired video.
    public init?(pairedVideoOf item: MediaItem, tuning: CompressionTuning = .default) {
        guard item.hasPairedVideo, item.pixelWidth > 0, item.pixelHeight > 0 else { return nil }
        let long = Double(max(item.pixelWidth, item.pixelHeight))
        let scale = min(1, Double(tuning.livePhotoVideoLongSide) / long)
        func even(_ value: Int) -> Int { max(2, Int((Double(value) * scale / 2).rounded()) * 2) }
        self.init(
            pixelWidth: even(item.pixelWidth), pixelHeight: even(item.pixelHeight),
            duration: tuning.livePhotoVideoDuration, fileSize: item.pairedVideoSize,
            frameRate: tuning.livePhotoVideoFrameRate, isHDR: item.traits.contains(.hdr))
    }

    /// bit/s.
    public var totalBitrate: Int {
        guard duration > 0 else { return 0 }
        return Int((Double(fileSize) * 8 / duration).rounded())
    }
}

public struct VideoTarget: Hashable, Sendable {
    public var codec: VideoCodec
    /// Before applying `preferredTransform` (the orientation is preserved).
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// `nil` keeps the original.
    public var maxFrameRate: Double?
    /// bit/s, never above the source.
    public var videoBitrate: Int
    /// bit/s; `nil` means no audio.
    public var audioBitrate: Int?
    /// 10-bit HDR (HLG / Dolby Vision) is only kept in HEVC.
    public var preservesHDR: Bool
    /// HDR is converted to SDR (H.264); requires a warning before starting.
    public var convertsHDRToSDR: Bool
    public var duration: TimeInterval

    /// Bytes.
    public var estimatedFileSize: Int64 {
        Int64((Double(videoBitrate + (audioBitrate ?? 0)) * duration / 8).rounded())
    }
}

extension VideoSettings {
    /// Resolution and bitrate never exceed the source; orientation and aspect ratio are preserved. `nil` if the file
    /// has no duration or frame size.
    public func target(for source: VideoSource, tuning: CompressionTuning = .default) -> VideoTarget? {
        guard source.duration > 0, source.fileSize > 0, source.pixelWidth > 0, source.pixelHeight > 0 else {
            return nil
        }
        let size = resolution.fit(width: source.pixelWidth, height: source.pixelHeight)

        // Unknown track bitrates are estimated to add up to the file bitrate, with audio taking at most half.
        let total = source.totalBitrate
        let sourceAudio = source.audioBitrate ?? min(tuning.assumedSourceAudioBitrate, total / 2)
        let sourceVideo = max(1, source.videoBitrate ?? (total - sourceAudio))

        let audioBitrate: Int? =
            switch audio {
            case .removed: nil
            case .aac(let bitsPerSecond): sourceAudio > 0 ? min(bitsPerSecond, sourceAudio) : nil
            }

        let targetPixels = Double(size.width * size.height)
        var desired: Double
        switch bitrate {
        case .fractionOfSource(let fraction):
            let sourcePixels = Double(source.pixelWidth * source.pixelHeight)
            desired =
                Double(sourceVideo) * fraction * pow(targetPixels / sourcePixels, tuning.bitrateResolutionExponent)
        case .bitsPerSecond(let bitsPerSecond):
            desired = Double(bitsPerSecond)
            if let box = resolution.boundingBox {
                let ratio = targetPixels / Double(box.long * box.short)
                desired *= min(1, pow(ratio, tuning.bitrateResolutionExponent))
            }
        }
        if codec == .h264 {
            desired *= tuning.h264BitrateMultiplier
        }
        let videoBitrate = max(1, min(Int(desired.rounded()), sourceVideo))

        // A frame rate limit is needed only if the source is higher (or unknown).
        let maxFrameRate = frameRate.maxFramesPerSecond.flatMap { limit -> Double? in
            if let sourceRate = source.frameRate, sourceRate <= limit + 0.5 { return nil }
            return limit
        }

        return VideoTarget(
            codec: codec,
            pixelWidth: size.width,
            pixelHeight: size.height,
            maxFrameRate: maxFrameRate,
            videoBitrate: videoBitrate,
            audioBitrate: audioBitrate,
            preservesHDR: source.isHDR && codec == .hevc,
            convertsHDRToSDR: source.isHDR && codec == .h264,
            duration: source.duration
        )
    }
}

extension VideoResolutionLimit {
    /// Preserves the aspect ratio, never upscales. Sides are even, as codecs require.
    public func fit(width: Int, height: Int) -> (width: Int, height: Int) {
        guard let box = boundingBox else { return (width, height) }
        let long = Double(max(width, height))
        let short = Double(min(width, height))
        let scale = min(1, Double(box.long) / long, Double(box.short) / short)
        guard scale < 1 else { return (width, height) }
        return (Self.even(Double(width) * scale), Self.even(Double(height) * scale))
    }

    private static func even(_ value: Double) -> Int {
        max(2, Int((value / 2).rounded()) * 2)
    }
}
