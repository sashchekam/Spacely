import AVFoundation
import Foundation
import SpacelyCore
import os

/// Сжатие видео: `AVAssetReader` + `AVAssetWriter`, аппаратный HEVC / H.264.
///
/// Параметры дорожек (битрейт, частота кадров, HDR, звук) читаются из файла, целевые считает
/// `VideoSettings.target(for:)` из `SpacelyCore`. Ориентация (`preferredTransform`) и пропорции
/// сохраняются; HDR в HEVC остаётся 10-битным, в H.264 переводится в SDR. Результат проверяется:
/// файл читается, длительность и размер кадра совпадают, размер меньше 90% оригинала.
public struct VideoCompressor: MediaCompressor {
    public var outputDirectory: URL
    public var tuning: CompressionTuning

    /// Насколько длительность результата может отличаться от исходной, с: прореживание кадров
    /// и перекодирование звука сдвигают конец на долю секунды.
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
        return try await compress(
            asset: AVURLAsset(url: input.fileURL), originalSize: originalSize, settings: input.settings,
            progress: progress)
    }

    /// Сжать `AVAsset` — например, композицию замедленного видео, которую отдаёт PhotoKit.
    ///
    /// - Parameter originalSize: сколько места занимает оригинал; с ним сравнивается результат (правило 90%).
    public func compress(
        asset: AVAsset,
        originalSize: Int64,
        settings: CompressionSettings,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome {
        try Task.checkCancellation()
        progress(0)
        let start = ContinuousClock.now
        let source = try await VideoSourceInfo.load(from: asset, fileSize: originalSize)
        guard let target = settings.video.target(for: source.videoSource, tuning: tuning) else {
            throw CompressionError.unreadableSource
        }
        let encoding = EncodingSettings(source: source, target: target)
        let outputURL = try CompressionWorkspace.makeOutputURL(in: outputDirectory, pathExtension: "mov")
        do {
            let transcoder = try await Transcoder(
                asset: asset, settings: encoding, outputURL: outputURL, removesLocation: settings.removesLocation,
                progress: progress)
            try await transcoder.run()
            try Task.checkCancellation()
            try await Self.verify(outputURL, source: source, target: target)

            let resultSize = try CompressionWorkspace.fileSize(of: outputURL)
            Self.log(source: source, target: target, resultSize: resultSize, elapsed: ContinuousClock.now - start)
            progress(1)
            guard CompressionRules.isResultAccepted(originalSize: originalSize, resultSize: resultSize) else {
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

// MARK: - Проверка результата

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
