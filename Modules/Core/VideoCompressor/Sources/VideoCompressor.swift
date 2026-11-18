import AVFoundation
import Foundation
import SpacelyCore
import os

/// `AVAssetReader` + `AVAssetWriter` with hardware HEVC / H.264.
///
/// Track parameters (bitrate, frame rate, HDR, audio) are read from the file; targets come from
/// `VideoSettings.target(for:)`. Orientation (`preferredTransform`) and aspect ratio are preserved; HDR stays 10-bit in
/// HEVC and is converted to SDR in H.264. The result is verified: readable, same duration and frame size, smaller than
/// 90% of the original.
public struct VideoCompressor: MediaCompressor {
    public var outputDirectory: URL
    public var tuning: CompressionTuning

    /// Seconds: frame dropping and audio re-encoding shift the end by a fraction of a second.
    static let durationTolerance: Double = 0.25

    private static let logger = Logger(subsystem: "Spacely", category: "VideoCompressor")

    public init(outputDirectory: URL = CompressionWorkspace.defaultDirectory, tuning: CompressionTuning = .default) {
        self.outputDirectory = outputDirectory
        self.tuning = tuning
    }

    public func compress(
        _ input: CompressionInput,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome {
        let originalSize = try CompressionWorkspace.fileSize(of: input.fileURL)
        let file = AVURLAsset(url: input.fileURL)
        guard let timeline = input.timeline else {
            return try await compress(
                asset: file, originalSize: originalSize, settings: input.settings,
                appliesSizeRule: input.appliesSizeRule, progress: progress)
        }
        // Slow motion: the Photos composition is rebuilt from the file copy; metadata comes from the file.
        let composition = try await Self.composition(from: file, timeline: timeline)
        return try await compress(
            asset: composition, metadataSource: file, originalSize: originalSize, settings: input.settings,
            appliesSizeRule: input.appliesSizeRule, progress: progress)
    }

    /// Compresses an `AVAsset`, e.g. a slow-motion composition.
    ///
    /// - Parameters:
    ///   - metadataSource: where to take file metadata (date, camera, location) from; `asset` by default.
    ///     A composition has no metadata of its own, so it comes from the underlying file.
    ///   - originalSize: the original's size the result is compared with (the 90% rule).
    ///   - appliesSizeRule: `false` when the caller applies the 90% rule (a Live Photo part).
    public func compress(
        asset: AVAsset,
        metadataSource: AVAsset? = nil,
        originalSize: Int64,
        settings: CompressionSettings,
        appliesSizeRule: Bool = true,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome {
        try Task.checkCancellation()
        progress(0)
        let start = ContinuousClock.now
        var source = try await VideoSourceInfo.load(from: asset, fileSize: originalSize)
        if let metadataSource, metadataSource !== asset,
            let fileRate = try? await metadataSource.loadTracks(withMediaType: .video).first?.load(.nominalFrameRate),
            fileRate > 0
        {
            // A composition's frame rate is averaged over retimed ranges (120 fps slowed down 4× gives 48), while the
            // limit must follow the regular ranges, i.e. the file.
            source.frameRate = max(source.frameRate ?? 0, Double(fileRate))
        }
        guard let target = settings.video.target(for: source.videoSource, tuning: tuning) else {
            throw CompressionError.unreadableSource
        }
        // Audio of a composition with retimed ranges must be decoded: copied compressed packets wouldn't slow down.
        let encoding = EncodingSettings(
            source: source, target: target, allowsAudioPassthrough: !(asset is AVComposition))
        let outputURL = try CompressionWorkspace.makeOutputURL(in: outputDirectory, pathExtension: "mov")
        do {
            let transcoder = try await Transcoder(
                asset: asset, metadataSource: metadataSource ?? asset, settings: encoding, outputURL: outputURL,
                removesLocation: settings.removesLocation, progress: progress)
            try await transcoder.run()
            try Task.checkCancellation()
            try await Self.verify(outputURL, source: source, target: target)

            let resultSize = try CompressionWorkspace.fileSize(of: outputURL)
            Self.log(source: source, target: target, resultSize: resultSize, elapsed: ContinuousClock.now - start)
            progress(1)
            let accepted =
                !appliesSizeRule
                || CompressionRules.isResultAccepted(originalSize: originalSize, resultSize: resultSize)
            guard accepted else {
                CompressionWorkspace.removeItem(at: outputURL)
                return .alreadyOptimal(originalSize: originalSize, resultSize: resultSize)
            }
            return .compressed(CompressedFile(url: outputURL, originalSize: originalSize, resultSize: resultSize))
        } catch {
            CompressionWorkspace.removeItem(at: outputURL)
            if !(error is CancellationError) {
                Self.logger.error("Сжатие не удалось: \(String(describing: error), privacy: .public)")
            }
            throw error
        }
    }
}

// MARK: - Composition

extension VideoCompressor {
    static func composition(from file: AVURLAsset, timeline: VideoTimeline) async throws -> AVComposition {
        let composition = AVMutableComposition()
        do {
            for track in timeline.tracks {
                guard let sourceTrack = try await file.loadTrack(withTrackID: track.sourceTrackID),
                    let compositionTrack = composition.addMutableTrack(
                        withMediaType: sourceTrack.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { throw CompressionError.unreadableSource }
                for segment in track.segments {
                    let target = CMTimeRange(segment.target)
                    guard let source = segment.source.map(CMTimeRange.init) else {
                        compositionTrack.insertEmptyTimeRange(target)
                        continue
                    }
                    try compositionTrack.insertTimeRange(source, of: sourceTrack, at: target.start)
                    if segment.isRetimed {
                        compositionTrack.scaleTimeRange(
                            CMTimeRange(start: target.start, duration: source.duration), toDuration: target.duration)
                    }
                }
                compositionTrack.preferredTransform = try await sourceTrack.load(.preferredTransform)
            }
        } catch let error as CompressionError {
            throw error
        } catch {
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            throw CompressionError.unreadableSource
        }
        return composition
    }
}

extension CMTime {
    init(_ time: VideoTimeline.Time) {
        self.init(value: time.value, timescale: time.timescale)
    }
}

extension CMTimeRange {
    init(_ range: VideoTimeline.TimeRange) {
        self.init(start: CMTime(range.start), duration: CMTime(range.duration))
    }
}

// MARK: - Result verification

extension VideoCompressor {
    static func verify(_ url: URL, source: VideoSourceInfo, target: VideoTarget) async throws {
        let asset = AVURLAsset(url: url)
        let isReadable: Bool
        let duration: Double
        let videoTracks: [AVAssetTrack]
        let audioTracks: [AVAssetTrack]
        do {
            let (readable, time) = try await asset.load(.isReadable, .duration)
            isReadable = readable
            duration = time.seconds
            videoTracks = try await asset.loadTracks(withMediaType: .video)
            audioTracks = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw CompressionError.invalidResult("Результат не читается: \(error.localizedDescription)")
        }
        guard isReadable, let videoTrack = videoTracks.first else {
            throw CompressionError.invalidResult("Результат не читается")
        }
        guard abs(duration - source.duration) <= durationTolerance else {
            throw CompressionError.invalidResult(
                "Длительность \(duration.formatted()) с вместо \(source.duration.formatted()) с")
        }
        let size = try await videoTrack.load(.naturalSize)
        guard Int(size.width.rounded()) == target.pixelWidth, Int(size.height.rounded()) == target.pixelHeight else {
            throw CompressionError.invalidResult(
                "Размер кадра \(Int(size.width))×\(Int(size.height)) вместо \(target.pixelWidth)×\(target.pixelHeight)")
        }
        let expectsAudio = source.audio != nil && target.audioBitrate != nil
        guard expectsAudio == !audioTracks.isEmpty else {
            throw CompressionError.invalidResult(expectsAudio ? "Пропал звук" : "Звук не удалён")
        }
    }

    private static func log(source: VideoSourceInfo, target: VideoTarget, resultSize: Int64, elapsed: Duration) {
        let ratio = Double(resultSize) / Double(max(source.fileSize, 1))
        logger.info(
            """
            \(source.pixelWidth)×\(source.pixelHeight) \(source.frameRate ?? 0, format: .fixed(precision: 2)) fps \
            \(source.videoBitrate ?? 0) бит/с\(source.isHDR ? " HDR" : "") → \
            \(target.codec.rawValue, privacy: .public) \(target.pixelWidth)×\(target.pixelHeight) \
            \(target.videoBitrate) бит/с; \(source.fileSize) → \(resultSize) байт \
            (\(ratio * 100, format: .fixed(precision: 1))%, прогноз \(target.estimatedFileSize)) за \
            \(elapsed.formatted(.units(allowed: [.seconds, .milliseconds])), privacy: .public)
            """)
    }
}
