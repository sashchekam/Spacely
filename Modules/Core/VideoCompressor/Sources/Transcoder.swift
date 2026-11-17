import AVFoundation
import Foundation
import SpacelyCore

/// Перекодирование `AVAssetReader` → `AVAssetWriter`.
///
/// Ридер и писатель не потокобезопасны, поэтому всё взаимодействие с ними — на одной последовательной
/// очереди (`queue`): подкачка дорожек (`requestMediaDataWhenReady`), завершение и отмена.
/// Отсюда `@unchecked Sendable`.
final class Transcoder: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let tracks: [Track]
    private let duration: Double
    private let progress: @Sendable (Double) -> Void
    private let queue = DispatchQueue(label: "Spacely.VideoCompressor.Transcoder", qos: .userInitiated)

    // Состояние — только на `queue`.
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

    /// - Parameter metadataSource: откуда взять метаданные файла (у композиции их нет — берутся из её файла).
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

        // Видео.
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

        // Звук.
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

        // Дорожки метаданных Live Photo (момент кадра) — копией, без них «Фото» не соберут пару.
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

    /// Перекодировать файл. Отмена задачи прерывает работу и бросает `CancellationError`.
    func run() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                queue.async { self.start(continuation) }
            }
        } onCancel: {
            queue.async { self.cancel() }
        }
    }

    // MARK: - На очереди

    private func start(_ continuation: CheckedContinuation<Void, any Error>) {
        self.continuation = continuation
        // Задачу отменили ещё до старта.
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
            // weak — на всякий случай: после `markAsFinished` вход отпускает блок (проверено тестом
            // `transcoderIsReleased`), но после отмены это не задокументировано, а блок держит транскодер.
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
        guard state == .running else { return }  // idle — проверит start, finishing — didFinishWriting.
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
        // Не чаще, чем на каждый процент.
        guard value - reportedProgress >= 0.01 else { return }
        reportedProgress = value
        progress(value)
    }
}

/// Метаданные парного видео Live Photo.
///
/// «Фото» собирают Live Photo из кадра и видео с общим идентификатором: в кадре — `MakerApple` «17»,
/// в видео — `com.apple.quicktime.content.identifier` (переносится с остальными метаданными файла)
/// и дорожка метаданных с моментом кадра `com.apple.quicktime.still-image-time`.
enum LivePhotoMetadata {
    static let stillImageTimeIdentifier = "mdta/com.apple.quicktime.still-image-time"
    static let contentIdentifierKey = "com.apple.quicktime.content.identifier"

    /// Дорожки метаданных, которые нужно скопировать: только у видео Live Photo (есть момент кадра).
    /// Дорожки с геолокацией пропускаются, если её просили удалить.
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

/// Прореживание кадров до заданной частоты: из кадров, попавших в одну «ячейку» длительностью 1/fps,
/// остаётся первый. В среднем выходит ровно min(исходная, целевая) частота — в том числе 60 → 24
/// и 59,94 → 30, где «каждый второй кадр» не работает.
struct FrameDecimator {
    let maxFrameRate: Double?
    private var lastSlot = Int64.min

    init(maxFrameRate: Double?) {
        self.maxFrameRate = maxFrameRate
    }

    mutating func shouldKeep(_ time: CMTime) -> Bool {
        guard let maxFrameRate, time.isNumeric else { return true }
        // Небольшой запас против ошибок округления (2/60 · 30 = 0,99999…).
        let slot = Int64((time.seconds * maxFrameRate + 1e-3).rounded(.down))
        guard slot > lastSlot else { return false }
        lastSlot = slot
        return true
    }
}
