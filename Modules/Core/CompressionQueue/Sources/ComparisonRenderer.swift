import AVFoundation
import Foundation
import ImageIO
import SpacelyCore
import os

/// Кадры для сравнения до/после: сжатие без записи в галерею.
///
/// - Фото: оригинал сжимается целиком теми же настройками, что и в очереди.
/// - Видео: сжимается фрагмент `ComparisonFrames.fragmentDuration` вокруг выбранного момента (композицией
///   `VideoTimeline`), из оригинала и результата берётся кадр в этот момент. Кадр из середины фрагмента —
///   не ключевой, поэтому видны настоящие артефакты межкадрового сжатия. У замедленного видео фрагмент
///   берётся из файла как есть: качество кадров от замедления не зависит.
///
/// Правило 90% не применяется: показывается результат любого размера. Временные файлы удаляются сразу.
public struct ComparisonRenderer: Sendable {
    public var loader: any OriginalLoader
    public var photoCompressor: any MediaCompressor
    public var videoCompressor: any MediaCompressor
    /// Временная папка; компрессоры должны писать результаты в неё же или в свою (их файлы тоже удаляются).
    public var workspace: URL

    private static let logger = Logger(subsystem: "Spacely", category: "Comparison")

    public init(
        loader: any OriginalLoader,
        photoCompressor: any MediaCompressor,
        videoCompressor: any MediaCompressor,
        workspace: URL = URL.temporaryDirectory.appending(path: "Comparison", directoryHint: .isDirectory)
    ) {
        self.loader = loader
        self.photoCompressor = photoCompressor
        self.videoCompressor = videoCompressor
        self.workspace = workspace
    }

    public func frames(
        for item: MediaItem, settings: CompressionSettings, at time: TimeInterval
    ) async throws -> ComparisonFrames {
        let directory = workspace.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: directory) }
        // Сравнение просят явно — оригинал из iCloud загружается без вопросов.
        let original = try await loader.loadOriginal(
            of: item.id, into: directory, allowsDownload: true, includesPairedVideo: false, progress: { _ in })
        do {
            switch item.kind {
            case .photo:
                return try await photoFrames(original.fileURL, item: item, settings: settings)
            case .video:
                return try await videoFrames(original.fileURL, settings: settings, at: time)
            }
        } catch {
            if !(error is CancellationError) {
                Self.logger.error("Сравнение не готово: \(String(describing: error), privacy: .public)")
            }
            throw error
        }
    }

    // MARK: - Фото

    private func photoFrames(_ source: URL, item: MediaItem, settings: CompressionSettings) async throws
        -> ComparisonFrames
    {
        let outcome = try await photoCompressor.compress(
            CompressionInput(fileURL: source, settings: settings, traits: item.traits, appliesSizeRule: false),
            progress: { _ in })
        let result = try Self.file(from: outcome)
        defer { CompressionWorkspace.removeItem(at: result.url) }
        return ComparisonFrames(original: try Self.image(at: source), compressed: try Self.image(at: result.url))
    }

    /// Кадр файла, уже повёрнутый по EXIF, не больше `ComparisonFrames.maxPixelSize`.
    static func image(at url: URL) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: ComparisonFrames.maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw CompressionError.unreadableSource }
        return image
    }

    // MARK: - Видео

    private func videoFrames(_ source: URL, settings: CompressionSettings, at time: TimeInterval) async throws
        -> ComparisonFrames
    {
        let file = AVURLAsset(url: source)
        let duration = try await file.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw CompressionError.unreadableSource }
        let moment = min(max(0, time), duration)
        let start = ComparisonFrames.fragmentStart(around: moment, duration: duration)
        let length = min(ComparisonFrames.fragmentDuration, duration - start)

        let timeline = try await Self.fragment(of: file, start: start, duration: length)
        let outcome = try await videoCompressor.compress(
            CompressionInput(fileURL: source, settings: settings, timeline: timeline, appliesSizeRule: false),
            progress: { _ in })
        let result = try Self.file(from: outcome)
        defer { CompressionWorkspace.removeItem(at: result.url) }

        async let original = Self.frame(of: file, at: moment)
        async let compressed = Self.frame(of: AVURLAsset(url: result.url), at: moment - start)
        return ComparisonFrames(original: try await original, compressed: try await compressed, time: moment)
    }

    /// Фрагмент файла: видео и звук с `start`, без замедления.
    static func fragment(of file: AVURLAsset, start: TimeInterval, duration: TimeInterval) async throws -> VideoTimeline
    {
        let timescale: Int32 = 600
        func time(_ seconds: TimeInterval) -> VideoTimeline.Time {
            VideoTimeline.Time(value: Int64((seconds * Double(timescale)).rounded()), timescale: timescale)
        }
        let source = VideoTimeline.TimeRange(start: time(start), duration: time(duration))
        let target = VideoTimeline.TimeRange(start: time(0), duration: time(duration))
        var tracks: [VideoTimeline.Track] = []
        for mediaType in [AVMediaType.video, .audio] {
            guard let track = try await file.loadTracks(withMediaType: mediaType).first else { continue }
            tracks.append(
                VideoTimeline.Track(
                    sourceTrackID: track.trackID, segments: [VideoTimeline.Segment(source: source, target: target)]))
        }
        guard !tracks.isEmpty else { throw CompressionError.unreadableSource }
        return VideoTimeline(tracks: tracks)
    }

    /// Кадр видео в момент `seconds` (точно, без допуска), повёрнутый по `preferredTransform`.
    static func frame(of asset: AVAsset, at seconds: TimeInterval) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let side = CGFloat(ComparisonFrames.maxPixelSize)
        generator.maximumSize = CGSize(width: side, height: side)
        do {
            return try await generator.image(at: CMTime(seconds: max(0, seconds), preferredTimescale: 600)).image
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw CompressionError.unreadableSource
        }
    }

    private static func file(from outcome: CompressionOutcome) throws -> CompressedFile {
        guard case .compressed(let file) = outcome else {
            throw CompressionError.invalidResult("Нет результата для сравнения")
        }
        return file
    }
}

extension ComparisonClient {
    public static func live(renderer: ComparisonRenderer) -> Self {
        Self(frames: { item, settings, time in
            try await renderer.frames(for: item, settings: settings, at: time)
        })
    }
}
