import AVFoundation
import Foundation
import SpacelyCore

/// `AVAssetReader` → `AVAssetWriter` transcoding.
///
/// The reader and writer aren't thread-safe, so all interaction with them happens on one serial queue (`queue`):
/// feeding tracks (`requestMediaDataWhenReady`), finishing and cancelling. Hence `@unchecked Sendable`.
final class Transcoder: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let tracks: [Track]
    private let duration: Double
    private let progress: @Sendable (Double) -> Void
    private let queue = DispatchQueue(label: "Spacely.VideoCompressor.Transcoder", qos: .userInitiated)

    // Accessed only on `queue`.
    private var state: State = .idle
    private var continuation: CheckedContinuation<Void, any Error>?
    private var decimator: FrameDecimator
    private var reportedProgress = 0.0
    private var isCancelRequested = false

    private enum State {
        case idle, running, finishing, done
    }

    private final class Track {
        let output: AVAssetReaderOutput
        let input: AVAssetWriterInput
        let isVideo: Bool
        var isFinished = false

        init(output: AVAssetReaderOutput, input: AVAssetWriterInput, isVideo: Bool) {
            self.output = output
            self.input = input
            self.isVideo = isVideo
        }
    }

    /// - Parameter metadataSource: where to take file metadata from (a composition has none, so it comes from its
    ///   file).
    init(
        asset: AVAsset,
        metadataSource: AVAsset,
        settings: EncodingSettings,
        outputURL: URL,
        removesLocation: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw CompressionError.unreadableSource
        }
        let audioTrack = try await VideoSourceInfo.preferredAudioTrack(of: asset)
        let audioFormat = try await audioTrack?.load(.formatDescriptions).first
        let metadata = try await metadataSource.load(.metadata)
        let livePhotoTracks = try await LivePhotoMetadata.tracks(of: asset, removesLocation: removesLocation)

        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: asset)
            writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
        } catch {
            throw CompressionError.encodingFailed(error.localizedDescription)
        }
        writer.metadata = EncodingSettings.metadata(metadata, removesLocation: removesLocation)

        let videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: settings.videoReaderSettings)
        videoOutput.alwaysCopiesSampleData = false
        let videoSettings = settings.videoWriterSettings
        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
            throw CompressionError.encodingFailed("Писатель не принимает настройки видео")
        }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.transform = settings.source.preferredTransform
        videoInput.expectsMediaDataInRealTime = false
        var tracks = [Track(output: videoOutput, input: videoInput, isVideo: true)]

        if let audioTrack {
            switch settings.audio {
            case .none:
                break
            case .passthrough:
                let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: audioFormat)
                tracks.append(Track(output: output, input: input, isVideo: false))
            case .aac(let bitrate, let sampleRate, let channels):
                let output = AVAssetReaderTrackOutput(
                    track: audioTrack,
                    outputSettings: settings.audioReaderSettings(sampleRate: sampleRate, channels: channels))
                output.alwaysCopiesSampleData = false
                let audioSettings = settings.audioWriterSettings(
                    bitrate: bitrate, sampleRate: sampleRate, channels: channels)
                guard writer.canApply(outputSettings: audioSettings, forMediaType: .audio) else {
                    throw CompressionError.encodingFailed("Писатель не принимает настройки звука")
                }
                tracks.append(
                    Track(
                        output: output, input: AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings),
                        isVideo: false))
            }
        }

        // Live Photo metadata tracks (still image time) are copied as is; without them Photos can't pair the files.
        for (metadataTrack, format) in livePhotoTracks {
            let output = AVAssetReaderTrackOutput(track: metadataTrack, outputSettings: nil)
            let input = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
            tracks.append(Track(output: output, input: input, isVideo: false))
        }

        for track in tracks {
            guard reader.canAdd(track.output), writer.canAdd(track.input) else {
                throw CompressionError.encodingFailed("Не удалось подключить дорожку")
            }
            reader.add(track.output)
            writer.add(track.input)
        }
        self.reader = reader
        self.writer = writer
        self.tracks = tracks
        self.duration = settings.source.duration
        self.decimator = FrameDecimator(maxFrameRate: settings.target.maxFrameRate)
        self.progress = progress
    }

    /// Cancelling the task stops the work and throws `CancellationError`.
    func run() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                queue.async { self.start(continuation) }
            }
        } onCancel: {
            queue.async { self.cancel() }
        }
    }

    // MARK: - On the queue

    private func start(_ continuation: CheckedContinuation<Void, any Error>) {
        self.continuation = continuation
        guard !isCancelRequested else {
            finish(with: .failure(CancellationError()))
            return
        }
        guard reader.startReading() else {
            fail(reader.error)
            return
        }
        guard writer.startWriting() else {
            fail(writer.error)
            return
        }
        writer.startSession(atSourceTime: .zero)
        state = .running
        for index in tracks.indices {
            // `weak` just in case: after `markAsFinished` the input releases the block (checked by
            // `transcoderIsReleased`), but after cancellation that isn't documented, and the block retains the
            // transcoder.
            tracks[index].input.requestMediaDataWhenReady(on: queue) { [weak self] in self?.pump(index) }
        }
    }

    private func pump(_ index: Int) {
        let track = tracks[index]
        while state == .running, !track.isFinished, track.input.isReadyForMoreMediaData {
            guard let sample = track.output.copyNextSampleBuffer() else {
                if reader.status == .failed {
                    fail(reader.error)
                    return
                }
                track.isFinished = true
                track.input.markAsFinished()
                if tracks.allSatisfy(\.isFinished) {
                    finishWriting()
                }
                return
            }
            if track.isVideo {
                let time = CMSampleBufferGetPresentationTimeStamp(sample)
                guard decimator.shouldKeep(time) else { continue }
                report(time)
            }
            guard track.input.append(sample) else {
                fail(writer.error)
                return
            }
        }
    }

    private func finishWriting() {
        state = .finishing
        writer.finishWriting {
            self.queue.async { self.didFinishWriting() }
        }
    }

    private func didFinishWriting() {
        guard state == .finishing else { return }
        if writer.status != .completed {
            fail(writer.error)
        } else if isCancelRequested {
            finish(with: .failure(CancellationError()))
        } else {
            finish(with: .success(()))
        }
    }

    private func cancel() {
        isCancelRequested = true
        guard state == .running else { return }  // idle: start checks it; finishing: didFinishWriting does.
        stopAll()
        finish(with: .failure(CancellationError()))
    }

    private func fail(_ error: (any Error)?) {
        guard state != .done else { return }
        stopAll()
        finish(with: .failure(CompressionError.encodingFailed(error?.localizedDescription ?? "Неизвестная ошибка")))
    }

    private func stopAll() {
        if reader.status == .reading {
            reader.cancelReading()
        }
        if writer.status == .writing {
            writer.cancelWriting()
        }
    }

    private func finish(with result: Result<Void, any Error>) {
        state = .done
        continuation?.resume(with: result)
        continuation = nil
    }

    private func report(_ time: CMTime) {
        guard duration > 0, time.isNumeric else { return }
        let value = min(max(time.seconds / duration, 0), 1)
        // At most once per percent.
        guard value - reportedProgress >= 0.01 else { return }
        reportedProgress = value
        progress(value)
    }
}

/// Live Photo paired video metadata.
///
/// Photos pairs a still and a video by a shared identifier: `MakerApple` "17" in the still,
/// `com.apple.quicktime.content.identifier` in the video (carried over with the rest of the file metadata) plus a
/// metadata track with the still time `com.apple.quicktime.still-image-time`.
enum LivePhotoMetadata {
    static let stillImageTimeIdentifier = "mdta/com.apple.quicktime.still-image-time"
    static let contentIdentifierKey = "com.apple.quicktime.content.identifier"

    /// Only Live Photo videos have them (the still time). Location tracks are skipped if location removal was
    /// requested.
    static func tracks(of asset: AVAsset, removesLocation: Bool) async throws
        -> [(AVAssetTrack, CMFormatDescription)]
    {
        var described: [(track: AVAssetTrack, format: CMFormatDescription, identifiers: [String])] = []
        for track in try await asset.loadTracks(withMediaType: .metadata) {
            guard let format = try await track.load(.formatDescriptions).first else { continue }
            let identifiers = CMMetadataFormatDescriptionGetIdentifiers(format) as? [String] ?? []
            described.append((track, format, identifiers))
        }
        guard described.contains(where: { $0.identifiers.contains(stillImageTimeIdentifier) }) else { return [] }
        return described.compactMap { entry in
            let hasLocation = entry.identifiers.contains { $0.localizedCaseInsensitiveContains("location") }
            return removesLocation && hasLocation ? nil : (entry.track, entry.format)
        }
    }
}

/// Drops frames down to the target rate: of the frames in one 1/fps slot, the first one stays. On average this gives
/// exactly min(source, target) fps, including 60 → 24 and 59.94 → 30, where "every other frame" doesn't work.
struct FrameDecimator {
    let maxFrameRate: Double?
    private var lastSlot = Int64.min

    init(maxFrameRate: Double?) {
        self.maxFrameRate = maxFrameRate
    }

    mutating func shouldKeep(_ time: CMTime) -> Bool {
        guard let maxFrameRate, time.isNumeric else { return true }
        // A small margin against rounding errors (2/60 · 30 = 0.99999…).
        let slot = Int64((time.seconds * maxFrameRate + 1e-3).rounded(.down))
        guard slot > lastSlot else { return false }
        lastSlot = slot
        return true
    }
}
