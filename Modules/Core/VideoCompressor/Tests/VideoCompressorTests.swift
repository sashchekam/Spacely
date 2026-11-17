import AVFoundation
import Foundation
import SpacelyCore
import TestSupport
import Testing

@testable import VideoCompressor

struct VideoCompressorTests {
    let directory: URL
    let compressor: VideoCompressor

    init() throws {
        directory = try MediaFixtures.makeDirectory()
        compressor = VideoCompressor(outputDirectory: directory.appending(path: "out"))
    }

    @Test("«Сбалансированно»: HEVC, меньше оригинала, звук AAC ≤ 128 кбит/с, метаданные на месте")
    func balancedHEVC() async throws {
        let source = try await MediaFixtures.video(.init(), in: directory)
        let file = try await compressed(source)

        #expect(file.resultSize < file.originalSize / 2)
        let result = try await VideoProperties(file.url)
        #expect(result.codec == kCMVideoCodecType_HEVC)
        #expect(result.width == 1280 && result.height == 720)
        #expect(abs(result.duration - 1) < 0.1)
        #expect(result.audioCodec == kAudioFormatMPEG4AAC)
        #expect(try #require(result.audioBitrate) <= 140_000)
        #expect(result.model == MediaFixtures.cameraModel)
        #expect(result.location == MediaFixtures.locationISO6709)
    }

    @Test("Видео Live Photo: идентификатор пары и дорожка с моментом кадра переносятся")
    func keepsLivePhotoMetadata() async throws {
        let identifier = UUID().uuidString
        let source = try await MediaFixtures.video(
            .init(duration: 1.5, codec: .h264, livePhotoIdentifier: identifier), in: directory)
        let sourceIdentifiers = try await Self.metadataTrackIdentifiers(AVURLAsset(url: source))
        try #require(sourceIdentifiers.contains(LivePhotoMetadata.stillImageTimeIdentifier))

        var settings = CompressionSettings()
        settings.video.codec = .h264
        let file = try await compressed(source, settings: settings)

        let result = AVURLAsset(url: file.url)
        let metadata = try await result.load(.metadata)
        let contentIdentifier = metadata.first { $0.identifier == .quickTimeMetadataContentIdentifier }
        #expect(try await contentIdentifier?.load(.stringValue) == identifier)
        #expect(try await Self.metadataTrackIdentifiers(result).contains(LivePhotoMetadata.stillImageTimeIdentifier))
    }

    @Test("Обычное видео — без дорожек метаданных")
    func regularVideoHasNoMetadataTracks() async throws {
        let source = try await MediaFixtures.video(.init(duration: 0.5, codec: .h264), in: directory)
        let file = try await compressed(source)
        #expect(try await AVURLAsset(url: file.url).loadTracks(withMediaType: .metadata).isEmpty)
    }

    @Test("Замедленное видео: композиция «Фото» собирается из файла, участок растянут, звук перекодирован")
    func compressesSlowMotionTimeline() async throws {
        let source = try await MediaFixtures.video(
            .init(frameRate: 120, duration: 2, codec: .h264, bitrate: 10_000_000, audioBitrate: 96_000),
            in: directory)
        let file = AVURLAsset(url: source)
        let videoID = try #require(try await file.loadTracks(withMediaType: .video).first).trackID
        let audioID = try #require(try await file.loadTracks(withMediaType: .audio).first).trackID
        // 0–0,5 с как есть, 0,5–1,5 с замедлены вчетверо (до 4 с), 1,5–2 с как есть: всего 5 с.
        func range(_ start: Int64, _ duration: Int64) -> VideoTimeline.TimeRange {
            .init(start: .init(value: start, timescale: 600), duration: .init(value: duration, timescale: 600))
        }
        let segments: [VideoTimeline.Segment] = [
            .init(source: range(0, 300), target: range(0, 300)),
            .init(source: range(300, 600), target: range(300, 2400)),
            .init(source: range(900, 300), target: range(2700, 300)),
        ]
        let timeline = VideoTimeline(tracks: [
            .init(sourceTrackID: videoID, segments: segments), .init(sourceTrackID: audioID, segments: segments),
        ])
        #expect(timeline.isRetimed)

        var settings = CompressionSettings()
        settings.video.codec = .h264
        let outcome = try await compressor.compress(
            CompressionInput(fileURL: source, settings: settings, timeline: timeline, appliesSizeRule: false),
            progress: { _ in })
        guard case .compressed(let compressed) = outcome else {
            throw TestFailure("Ожидался сжатый файл, получено \(outcome)")
        }
        let result = try await VideoProperties(compressed.url)
        #expect(abs(result.duration - 5) < 0.1)
        #expect(result.audioCodec == kAudioFormatMPEG4AAC)
        // Метаданные — из файла: у композиции своих нет.
        #expect(result.model == MediaFixtures.cameraModel)
        // Обычные участки — 60 кадр/с (из 120), замедленный — 30: 0,5·60 + 4·30 + 0,5·60 = 180 кадров.
        #expect((170...190).contains(result.frameCount))
    }

    @Test("Кадр больше рамки пресета уменьшается до 1080p с сохранением пропорций")
    func downscalesToPresetBox() async throws {
        let source = try await MediaFixtures.video(.init(width: 2560, height: 1440, duration: 0.5), in: directory)
        let file = try await compressed(source)

        let result = try await VideoProperties(file.url)
        #expect(result.width == 1920 && result.height == 1080)
    }

    @Test("Вертикальное видео: preferredTransform сохраняется, кадр не поворачивается")
    func keepsTransform() async throws {
        let source = try await MediaFixtures.video(.init(rotation: 90), in: directory)
        let file = try await compressed(source)

        let original = try await VideoProperties(source)
        let result = try await VideoProperties(file.url)
        #expect(result.transform == original.transform)
        #expect(result.width == 1280 && result.height == 720)
    }

    @Test("«Максимальное сжатие»: 60 → 30 кадр/с")
    func reducesFrameRate() async throws {
        let source = try await MediaFixtures.video(.init(frameRate: 60), in: directory)
        let file = try await compressed(source, settings: CompressionSettings(preset: .maximum))

        let result = try await VideoProperties(file.url)
        #expect(abs(result.frameRate - 30) < 1)
        #expect((29...31).contains(result.frameCount))
    }

    @Test("«Удалить звук» убирает звуковую дорожку")
    func removesAudio() async throws {
        let source = try await MediaFixtures.video(.init(), in: directory)
        var settings = CompressionSettings()
        settings.video.audio = .removed
        let file = try await compressed(source, settings: settings)

        #expect(try await VideoProperties(file.url).audioCodec == nil)
    }

    @Test("Видео без звука сжимается без звуковой дорожки")
    func silentVideo() async throws {
        let source = try await MediaFixtures.video(.init(audioBitrate: nil), in: directory)
        let file = try await compressed(source)

        #expect(try await VideoProperties(file.url).audioCodec == nil)
    }

    @Test("HDR в HEVC остаётся 10-битным HLG")
    func preservesHDR() async throws {
        let source = try await MediaFixtures.video(.init(isHDR: true), in: directory)
        let original = try await VideoProperties(source)
        try #require(original.isHDR, "Фикстура должна распознаваться как HDR")

        let file = try await compressed(source)
        let result = try await VideoProperties(file.url)
        #expect(result.codec == kCMVideoCodecType_HEVC)
        #expect(result.isHDR)
        #expect(result.transferFunction == AVVideoTransferFunction_ITU_R_2100_HLG)
        #expect(result.bitsPerComponent == 10)
    }

    @Test("HDR в H.264 переводится в SDR BT.709")
    func convertsHDRToSDRForH264() async throws {
        let source = try await MediaFixtures.video(.init(isHDR: true), in: directory)
        var settings = CompressionSettings()
        settings.video.codec = .h264
        let file = try await compressed(source, settings: settings)

        let result = try await VideoProperties(file.url)
        #expect(result.codec == kCMVideoCodecType_H264)
        #expect(!result.isHDR)
        #expect(result.transferFunction == AVVideoTransferFunction_ITU_R_709_2)
    }

    @Test("H.264 → HEVC")
    func h264ToHEVC() async throws {
        let source = try await MediaFixtures.video(.init(codec: .h264), in: directory)
        let file = try await compressed(source)

        #expect(try await VideoProperties(file.url).codec == kCMVideoCodecType_HEVC)
    }

    @Test("«Удалять геолокацию» убирает ISO 6709 из метаданных, остальное остаётся")
    func removesLocation() async throws {
        let source = try await MediaFixtures.video(.init(), in: directory)
        var settings = CompressionSettings()
        settings.removesLocation = true
        let file = try await compressed(source, settings: settings)

        let result = try await VideoProperties(file.url)
        #expect(result.location == nil)
        #expect(result.model == MediaFixtures.cameraModel)
    }

    @Test("Битрейт уже ниже целевого — «Уже оптимален», файл удалён")
    func alreadyOptimal() async throws {
        let source = try await MediaFixtures.video(
            .init(width: 640, height: 360, bitrate: 300_000, audioBitrate: 64_000), in: directory)
        let outcome = try await compressor.compress(
            CompressionInput(fileURL: source, settings: CompressionSettings()), progress: { _ in })

        guard case .alreadyOptimal = outcome else {
            Issue.record("Ожидался «Уже оптимален», получено \(outcome)")
            return
        }
        #expect(try outputFiles().isEmpty)
    }

    @Test("Не видео — ошибка чтения")
    func unreadableSource() async throws {
        let source = try MediaFixtures.photo(.init(width: 400, height: 300), in: directory)
        await #expect(throws: CompressionError.unreadableSource) {
            try await compressor.compress(
                CompressionInput(fileURL: source, settings: CompressionSettings()), progress: { _ in })
        }
        #expect(try outputFiles().isEmpty)
    }

    @Test("Отмена посреди сжатия: CancellationError и никаких временных файлов")
    func cancellation() async throws {
        let source = try await MediaFixtures.video(.init(width: 1920, height: 1080, duration: 3), in: directory)
        let started = AsyncStream<Void>.makeStream()
        let compressor = compressor
        let task = Task {
            try await compressor.compress(
                CompressionInput(fileURL: source, settings: CompressionSettings()),
                progress: { value in if value > 0 { started.continuation.yield() } })
        }
        for await _ in started.stream { break }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try outputFiles().isEmpty)
    }

    @Test("Отмена до начала работы")
    func cancellationBeforeStart() async throws {
        let source = try await MediaFixtures.video(.init(duration: 0.5), in: directory)
        let compressor = compressor
        let task = Task {
            try await compressor.compress(
                CompressionInput(fileURL: source, settings: CompressionSettings()), progress: { _ in })
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try outputFiles().isEmpty)
    }

    @Test("Прогресс растёт и доходит до 1")
    func reportsProgress() async throws {
        let source = try await MediaFixtures.video(.init(), in: directory)
        let values = LockedValues()
        _ = try await compressor.compress(
            CompressionInput(fileURL: source, settings: CompressionSettings()), progress: { values.append($0) })

        #expect(values.all.first == 0)
        #expect(values.all.last == 1)
        #expect(values.all == values.all.sorted())
        #expect(values.all.count > 5)
    }

    @Test("Транскодер освобождается после работы — ридер и писатель не утекают")
    func transcoderIsReleased() async throws {
        let source = try await MediaFixtures.video(.init(duration: 0.5), in: directory)
        let asset = AVURLAsset(url: source)
        let info = try await VideoSourceInfo.load(
            from: asset, fileSize: try CompressionWorkspace.fileSize(of: source))
        let target = try #require(VideoSettings(preset: .balanced).target(for: info.videoSource))
        weak var released: Transcoder?
        do {
            let transcoder = try await Transcoder(
                asset: asset, metadataSource: asset, settings: EncodingSettings(source: info, target: target),
                outputURL: directory.appending(path: "released.mov"), removesLocation: false, progress: { _ in })
            released = transcoder
            try await transcoder.run()
        }
        // Последний блок на очереди транскодера может ещё выполняться.
        try await Task.sleep(for: .milliseconds(200))
        #expect(released == nil)
    }

    // MARK: - Помощники

    static func metadataTrackIdentifiers(_ asset: AVAsset) async throws -> [String] {
        var identifiers: [String] = []
        for track in try await asset.loadTracks(withMediaType: .metadata) {
            for format in try await track.load(.formatDescriptions) {
                identifiers += CMMetadataFormatDescriptionGetIdentifiers(format) as? [String] ?? []
            }
        }
        return identifiers
    }

    private func compressed(_ source: URL, settings: CompressionSettings = CompressionSettings()) async throws
        -> CompressedFile
    {
        let outcome = try await compressor.compress(
            CompressionInput(fileURL: source, settings: settings), progress: { _ in })
        guard case .compressed(let file) = outcome else {
            throw TestFailure("Ожидался сжатый файл, получено \(outcome)")
        }
        return file
    }

    private func outputFiles() throws -> [URL] {
        let url = compressor.outputDirectory
        guard FileManager.default.fileExists(atPath: url.path()) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
    }
}

// MARK: - Чистая логика

struct FrameDecimatorTests {
    private func keptFrames(sourceRate: Double, limit: Double?, seconds: Double = 2) -> Int {
        var decimator = FrameDecimator(maxFrameRate: limit)
        let count = Int((sourceRate * seconds).rounded())
        return (0..<count).filter { index in
            decimator.shouldKeep(CMTime(seconds: Double(index) / sourceRate, preferredTimescale: 600))
        }.count
    }

    @Test(
        "В среднем остаётся min(исходная, целевая) частота",
        arguments: [
            (60.0, 30.0, 60), (60.0, 24.0, 48), (30.0, 24.0, 48), (59.94, 30.0, 60), (30.0, 60.0, 60), (24.0, 30.0, 48),
        ])
    func averageRate(source: Double, limit: Double, expected: Int) {
        #expect(abs(keptFrames(sourceRate: source, limit: limit) - expected) <= 1)
    }

    @Test("Без ограничения кадры не выбрасываются")
    func noLimit() {
        #expect(keptFrames(sourceRate: 60, limit: nil) == 120)
    }
}

struct EncodingSettingsTests {
    private func source(audio: VideoSourceInfo.AudioInfo?, isHDR: Bool = false) -> VideoSourceInfo {
        VideoSourceInfo(
            duration: 10, pixelWidth: 1920, pixelHeight: 1080, preferredTransform: .identity, frameRate: 30,
            videoBitrate: 10_000_000, colorPrimaries: nil, transferFunction: nil, yCbCrMatrix: nil, isHDR: isHDR,
            audio: audio, fileSize: 13_000_000)
    }

    private func settings(_ source: VideoSourceInfo, _ video: VideoSettings = VideoSettings(preset: .balanced))
        -> EncodingSettings
    {
        EncodingSettings(source: source, target: video.target(for: source.videoSource)!)
    }

    @Test("AAC не выше целевого битрейта копируется без перекодирования")
    func passthrough() {
        let audio = VideoSourceInfo.AudioInfo(
            formatID: kAudioFormatMPEG4AAC, sampleRate: 48_000, channels: 2, bitrate: 96_000)
        guard case .passthrough = settings(source(audio: audio)).audio else {
            Issue.record("Ожидалось копирование дорожки")
            return
        }
    }

    @Test("AAC выше целевого перекодируется в битрейт пресета")
    func reencodesHighBitrate() {
        let audio = VideoSourceInfo.AudioInfo(
            formatID: kAudioFormatMPEG4AAC, sampleRate: 48_000, channels: 2, bitrate: 256_000)
        guard case .aac(let bitrate, 48_000, 2) = settings(source(audio: audio)).audio else {
            Issue.record("Ожидалось перекодирование")
            return
        }
        #expect(bitrate == 128_000)
    }

    @Test("Многоканальный звук и 96 кГц сводятся к стерео 48 кГц")
    func downmixes() {
        let audio = VideoSourceInfo.AudioInfo(
            formatID: kAudioFormatLinearPCM, sampleRate: 96_000, channels: 6, bitrate: 4_608_000)
        guard case .aac(_, 48_000, 2) = settings(source(audio: audio)).audio else {
            Issue.record("Ожидалось стерео 48 кГц")
            return
        }
    }

    @Test("«Удалить звук» и видео без звука — без дорожки")
    func noAudio() {
        var video = VideoSettings(preset: .balanced)
        video.audio = .removed
        let audio = VideoSourceInfo.AudioInfo(
            formatID: kAudioFormatMPEG4AAC, sampleRate: 48_000, channels: 2, bitrate: 256_000)
        guard case .none = settings(source(audio: audio), video).audio,
            case .none = settings(source(audio: nil)).audio
        else {
            Issue.record("Ожидалось отсутствие звука")
            return
        }
    }

    @Test("HDR без разметки в HEVC — 10 бит и HLG; в H.264 — 8 бит и BT.709")
    func hdrColor() {
        let hdr = source(audio: nil, isHDR: true)
        let hevc = settings(hdr)
        #expect(hevc.isTenBit)
        #expect(hevc.colorProperties?[AVVideoTransferFunctionKey] == AVVideoTransferFunction_ITU_R_2100_HLG)

        var video = VideoSettings(preset: .balanced)
        video.codec = .h264
        let h264 = settings(hdr, video)
        #expect(!h264.isTenBit)
        #expect(h264.colorProperties?[AVVideoTransferFunctionKey] == AVVideoTransferFunction_ITU_R_709_2)
    }

    @Test("Геолокация отфильтровывается из метаданных")
    func filtersLocation() {
        func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            return item
        }
        let items = [
            item(.quickTimeMetadataLocationISO6709, MediaFixtures.locationISO6709),
            item(.quickTimeUserDataLocationISO6709, MediaFixtures.locationISO6709),
            item(.quickTimeMetadataModel, MediaFixtures.cameraModel),
        ]
        #expect(EncodingSettings.metadata(items, removesLocation: false).count == 3)
        let filtered = EncodingSettings.metadata(items, removesLocation: true)
        #expect(filtered.map(\.identifier) == [.quickTimeMetadataModel])
    }
}

/// Что тесты проверяют у видеофайла.
struct VideoProperties {
    var codec: CMVideoCodecType?
    var width: Int
    var height: Int
    var transform: CGAffineTransform
    var duration: Double
    var frameRate: Double
    var frameCount: Int
    var isHDR: Bool
    var transferFunction: String?
    var bitsPerComponent: Int?
    var audioCodec: AudioFormatID?
    var audioBitrate: Float?
    var model: String?
    var location: String?

    init(_ url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        let (formats, characteristics) = try await track.load(.formatDescriptions, .mediaCharacteristics)
        let format = try #require(formats.first)
        codec = CMFormatDescriptionGetMediaSubType(format)
        width = Int(size.width)
        height = Int(size.height)
        self.transform = transform
        duration = try await asset.load(.duration).seconds
        frameRate = Double(try await track.load(.nominalFrameRate))
        isHDR = characteristics.contains(.containsHDRVideo)
        transferFunction =
            CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_TransferFunction)
            as? String
        bitsPerComponent =
            (CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_BitsPerComponent)
            as? NSNumber)?.intValue

        // Число кадров — чтением дорожки без декодирования.
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        reader.startReading()
        var frames = 0
        while let sample = output.copyNextSampleBuffer() {
            frames += CMSampleBufferGetNumSamples(sample)
        }
        frameCount = frames

        if let audio = try await asset.loadTracks(withMediaType: .audio).first {
            let (audioFormats, rate) = try await audio.load(.formatDescriptions, .estimatedDataRate)
            audioCodec = audioFormats.first.map { CMFormatDescriptionGetMediaSubType($0) }
            audioBitrate = rate
        }

        let metadata = try await asset.load(.metadata)
        func string(_ identifier: AVMetadataIdentifier) async -> String? {
            guard let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first
            else { return nil }
            return try? await item.load(.stringValue)
        }
        model = await string(.quickTimeMetadataModel)
        location = await string(.quickTimeMetadataLocationISO6709)
    }
}
