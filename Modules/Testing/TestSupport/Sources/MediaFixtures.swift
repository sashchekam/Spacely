import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

/// Синтетические медиа для тестов компрессоров: генерируются на лету, в git не хранятся.
///
/// Содержимое подобрано так, чтобы проверять поведение (размер, метаданные, HDR, поворот, звук),
/// а не качество: шум делает файлы «тяжёлыми», как снимки камеры. Калибровка прогнозов идёт
/// на реальных файлах из `Fixtures/` (`scripts/sim.sh calibrate`).
public enum MediaFixtures {
    /// Новая пустая временная папка для файлов одного теста.
    public static func makeDirectory() throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "Fixtures-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

// MARK: - Фото

extension MediaFixtures {
    public enum ColorSpace: Sendable {
        case sRGB
        case displayP3

        var name: CFString {
            switch self {
            case .sRGB: CGColorSpace.sRGB
            case .displayP3: CGColorSpace.displayP3
            }
        }
    }

    public enum PhotoContent: Sendable {
        /// Градиенты и шум — сжимается как снимок камеры.
        case camera
        /// Белый фон, «строки текста» и плашки — как скриншот.
        case screenshot
    }

    public struct PhotoOptions: Sendable {
        public var width: Int
        public var height: Int
        public var type: UTType
        /// Качество для JPEG / HEIC.
        public var quality: Double
        public var content: PhotoContent
        public var colorSpace: ColorSpace
        /// EXIF-ориентация 1…8; пиксели записываются как есть.
        public var orientation: Int
        public var hasLocation: Bool
        /// Кадр Live Photo: идентификатор пары в `MakerApple` «17» (см. `VideoOptions.livePhotoIdentifier`).
        public var livePhotoIdentifier: String?

        public init(
            width: Int = 2000,
            height: Int = 1500,
            type: UTType = .jpeg,
            quality: Double = 0.95,
            content: PhotoContent = .camera,
            colorSpace: ColorSpace = .displayP3,
            orientation: Int = 1,
            hasLocation: Bool = true,
            livePhotoIdentifier: String? = nil
        ) {
            self.width = width
            self.height = height
            self.type = type
            self.quality = quality
            self.content = content
            self.colorSpace = colorSpace
            self.orientation = orientation
            self.hasLocation = hasLocation
            self.livePhotoIdentifier = livePhotoIdentifier
        }
    }

    /// Ключ идентификатора пары Live Photo в `kCGImagePropertyMakerAppleDictionary`.
    public static let livePhotoMakerAppleKey = "17"

    /// Координаты, которые фикстуры пишут в GPS / ISO 6709.
    public static let location = (latitude: 55.7558, longitude: 37.6173)
    /// Модель камеры в EXIF / TIFF — по ней тесты проверяют перенос метаданных.
    public static let cameraModel = "Spacely Test Camera"

    public static func photo(_ options: PhotoOptions = PhotoOptions(), in directory: URL) throws -> URL {
        let image = try makeImage(options)
        let ext = options.type.preferredFilenameExtension ?? "img"
        let url = directory.appending(path: "photo-\(UUID().uuidString).\(ext)")
        guard
            let destination = CGImageDestinationCreateWithURL(url as CFURL, options.type.identifier as CFString, 1, nil)
        else { throw FixtureError.unsupported("Нет кодировщика \(options.type.identifier)") }

        var properties: [CFString: Any] = [
            kCGImagePropertyOrientation: options.orientation,
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Spacely",
                kCGImagePropertyTIFFModel: cameraModel,
            ],
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2025:06:01 12:00:00",
                kCGImagePropertyExifLensModel: "Test Lens",
            ],
        ]
        if options.type != .png {
            properties[kCGImageDestinationLossyCompressionQuality] = options.quality
        }
        if options.hasLocation {
            properties[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: location.latitude,
                kCGImagePropertyGPSLatitudeRef: "N",
                kCGImagePropertyGPSLongitude: location.longitude,
                kCGImagePropertyGPSLongitudeRef: "E",
            ]
        }
        if let identifier = options.livePhotoIdentifier {
            properties[kCGImagePropertyMakerAppleDictionary] = [livePhotoMakerAppleKey: identifier]
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw FixtureError.unsupported("Не записался \(ext)") }
        return url
    }

    static func makeImage(_ options: PhotoOptions) throws -> CGImage {
        let width = options.width
        let height = options.height
        guard let colorSpace = CGColorSpace(name: options.colorSpace.name),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw FixtureError.unsupported("CGContext") }

        var random = SplitMix64(seed: UInt64(width * 31 + height))
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        switch options.content {
        case .camera:
            let colors = [
                CGColor(colorSpace: colorSpace, components: [0.95, 0.35, 0.1, 1])!,
                CGColor(colorSpace: colorSpace, components: [0.1, 0.55, 0.9, 1])!,
            ]
            let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: [0, 1])!
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
            for _ in 0..<40 {
                let size = Double(min(width, height)) * (0.05 + random.unit() * 0.3)
                context.setFillColor(
                    CGColor(colorSpace: colorSpace, components: [random.unit(), random.unit(), random.unit(), 0.6])!)
                context.fillEllipse(
                    in: CGRect(
                        x: random.unit() * Double(width), y: random.unit() * Double(height), width: size, height: size))
            }
            // Шум в младших битах — «зерно» камеры, без него HEIC сжимает слишком хорошо.
            guard let data = context.data else { throw FixtureError.unsupported("CGContext.data") }
            let words = context.bytesPerRow * height / 8
            let pointer = data.bindMemory(to: UInt64.self, capacity: words)
            for index in 0..<words {
                pointer[index] = (pointer[index] & 0xF0F0_F0F0_F0F0_F0F0) | (random.next() & 0x0F0F_0F0F_0F0F_0F0F)
            }
        case .screenshot:
            context.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 1])!)
            context.fill(rect)
            context.setFillColor(CGColor(colorSpace: colorSpace, components: [0.2, 0.5, 0.95, 1])!)
            context.fill(CGRect(x: 0, y: height - height / 10, width: width, height: height / 10))
            context.setFillColor(CGColor(colorSpace: colorSpace, components: [0.1, 0.1, 0.12, 1])!)
            let line = max(12, height / 60)
            var y = line
            while y < height - height / 8 {
                var x = width / 20
                while x < width - width / 20 {
                    let word = Int(Double(line) * (1 + random.unit() * 4))
                    context.fill(CGRect(x: x, y: y, width: min(word, width - width / 20 - x), height: line * 2 / 3))
                    x += word + line / 2
                }
                y += line * 2
            }
        }
        guard let image = context.makeImage() else { throw FixtureError.unsupported("CGImage") }
        return image
    }
}

// MARK: - Видео

extension MediaFixtures {
    public struct VideoOptions: Sendable {
        public var width: Int
        public var height: Int
        public var frameRate: Int
        public var duration: Double
        public var codec: AVVideoCodecType
        /// Битрейт видеодорожки, бит/с.
        public var bitrate: Int
        /// 10-бит HEVC с HLG и BT.2020 — как HDR-видео iPhone.
        public var isHDR: Bool
        /// Поворот в `preferredTransform`, градусы (90 — вертикальное видео iPhone).
        public var rotation: Int
        /// Битрейт AAC, бит/с; `nil` — без звука.
        public var audioBitrate: Int?
        public var hasLocation: Bool
        /// Видео Live Photo: идентификатор пары (`com.apple.quicktime.content.identifier`) и дорожка
        /// с моментом кадра (`still-image-time`) посередине.
        public var livePhotoIdentifier: String?

        public init(
            width: Int = 1280,
            height: Int = 720,
            frameRate: Int = 30,
            duration: Double = 1,
            codec: AVVideoCodecType = .hevc,
            bitrate: Int = 20_000_000,
            isHDR: Bool = false,
            rotation: Int = 0,
            audioBitrate: Int? = 256_000,
            hasLocation: Bool = true,
            livePhotoIdentifier: String? = nil
        ) {
            self.width = width
            self.height = height
            self.frameRate = frameRate
            self.duration = duration
            self.codec = codec
            self.bitrate = bitrate
            self.isHDR = isHDR
            self.rotation = rotation
            self.audioBitrate = audioBitrate
            self.hasLocation = hasLocation
            self.livePhotoIdentifier = livePhotoIdentifier
        }
    }

    /// Строка ISO 6709, которую фикстуры пишут в метаданные видео.
    public static let locationISO6709 = "+55.7558+037.6173/"

    public static func video(_ options: VideoOptions = VideoOptions(), in directory: URL) async throws -> URL {
        let url = directory.appending(path: "video-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)

        var compression: [String: Any] = [AVVideoAverageBitRateKey: options.bitrate]
        let colorProperties: [String: String]
        if options.isHDR {
            compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
            colorProperties = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        } else {
            colorProperties = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ]
        }
        let videoInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: options.isHDR ? AVVideoCodecType.hevc : options.codec,
                AVVideoWidthKey: options.width,
                AVVideoHeightKey: options.height,
                AVVideoColorPropertiesKey: colorProperties,
                AVVideoCompressionPropertiesKey: compression,
            ])
        videoInput.transform = CGAffineTransform(rotationAngle: Double(options.rotation) * .pi / 180)
        let pixelFormat =
            options.isHDR
            ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
                kCVPixelBufferWidthKey as String: options.width,
                kCVPixelBufferHeightKey as String: options.height,
            ])
        writer.add(videoInput)

        var audioInput: AVAssetWriterInput?
        if let audioBitrate = options.audioBitrate {
            let input = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: AudioTone.sampleRate,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: audioBitrate,
                ])
            writer.add(input)
            audioInput = input
        }

        var metadata: [AVMetadataItem] = []
        let creationDate = AVMutableMetadataItem()
        creationDate.identifier = .quickTimeMetadataCreationDate
        creationDate.value = "2025-06-01T12:00:00+0300" as NSString
        metadata.append(creationDate)
        let model = AVMutableMetadataItem()
        model.identifier = .quickTimeMetadataModel
        model.value = cameraModel as NSString
        metadata.append(model)
        if options.hasLocation {
            let location = AVMutableMetadataItem()
            location.identifier = .quickTimeMetadataLocationISO6709
            location.value = locationISO6709 as NSString
            metadata.append(location)
        }
        var stillImageTime: AVAssetWriterInputMetadataAdaptor?
        if let identifier = options.livePhotoIdentifier {
            let contentIdentifier = AVMutableMetadataItem()
            contentIdentifier.identifier = .quickTimeMetadataContentIdentifier
            contentIdentifier.value = identifier as NSString
            contentIdentifier.dataType = kCMMetadataBaseDataType_UTF8 as String
            metadata.append(contentIdentifier)
            stillImageTime = try LivePhotoTrack.makeAdaptor()
            if let input = stillImageTime?.assetWriterInput {
                writer.add(input)
            }
        }
        writer.metadata = metadata

        guard writer.startWriting() else { throw writer.error ?? FixtureError.unsupported("AVAssetWriter") }
        writer.startSession(atSourceTime: .zero)

        try await FixtureFeeder(
            writer: writer, videoInput: videoInput, adaptor: adaptor, audioInput: audioInput,
            stillImageTime: stillImageTime, options: options
        ).run()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? FixtureError.unsupported("finishWriting") }
        return url
    }
}

/// Подача кадров, звука и момента кадра Live Photo в `AVAssetWriter`: каждая дорожка — через
/// `requestMediaDataWhenReady` на одной последовательной очереди, как в `Transcoder`.
///
/// Писатель сам решает, какой дорожке нужны данные: ради чередования он держит одну неготовой, пока не получит
/// данные в другую. Цикл, который сам выбирает дорожку по `isReadyForMoreMediaData`, с тремя дорожками
/// (видео, звук, момент кадра) зависал через раз; на двух — на iOS 17.
private final class FixtureFeeder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "Spacely.MediaFixtures.video")
    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let audioInput: AVAssetWriterInput?
    private let stillImageTime: AVAssetWriterInputMetadataAdaptor?
    private let options: MediaFixtures.VideoOptions
    private let frames: FrameSource
    private let tone = AudioTone()
    private let frameCount: Int
    private let audioChunks: Int

    // Только на `queue`.
    private var frameIndex = 0
    private var chunkIndex = 0
    private var finished = Set<ObjectIdentifier>()
    private var continuation: CheckedContinuation<Void, any Error>?

    init(
        writer: AVAssetWriter,
        videoInput: AVAssetWriterInput,
        adaptor: AVAssetWriterInputPixelBufferAdaptor,
        audioInput: AVAssetWriterInput?,
        stillImageTime: AVAssetWriterInputMetadataAdaptor?,
        options: MediaFixtures.VideoOptions
    ) {
        self.writer = writer
        self.videoInput = videoInput
        self.adaptor = adaptor
        self.audioInput = audioInput
        self.stillImageTime = stillImageTime
        self.options = options
        frames = FrameSource(width: options.width, height: options.height, isTenBit: options.isHDR)
        frameCount = Int((Double(options.frameRate) * options.duration).rounded())
        audioChunks =
            audioInput == nil ? 0 : Int((options.duration * AudioTone.sampleRate).rounded(.up)) / AudioTone.chunk
    }

    private var inputs: [AVAssetWriterInput] {
        [videoInput] + [audioInput, stillImageTime?.assetWriterInput].compactMap { $0 }
    }

    func run() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async { self.start(continuation) }
        }
    }

    private func start(_ continuation: CheckedContinuation<Void, any Error>) {
        self.continuation = continuation
        videoInput.requestMediaDataWhenReady(on: queue) { [weak self] in self?.feedVideo() }
        audioInput?.requestMediaDataWhenReady(on: queue) { [weak self] in self?.feedAudio() }
        stillImageTime?.assetWriterInput.requestMediaDataWhenReady(on: queue) { [weak self] in
            self?.feedStillImageTime()
        }
    }

    private func feedVideo() {
        while continuation != nil, frameIndex < frameCount, videoInput.isReadyForMoreMediaData {
            do {
                guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? FixtureError.unsupported("pool") }
                let buffer = try frames.makeBuffer(index: frameIndex, pool: pool, isHDR: options.isHDR)
                let time = CMTime(value: CMTimeValue(frameIndex), timescale: CMTimeScale(options.frameRate))
                guard adaptor.append(buffer, withPresentationTime: time) else {
                    throw writer.error ?? FixtureError.unsupported("append video")
                }
                frameIndex += 1
            } catch {
                fail(error)
                return
            }
        }
        if frameIndex >= frameCount {
            finish(videoInput)
        }
    }

    private func feedAudio() {
        guard let audioInput else { return }
        while continuation != nil, chunkIndex < audioChunks, audioInput.isReadyForMoreMediaData {
            do {
                let sample = try tone.makeSampleBuffer(chunk: chunkIndex)
                guard audioInput.append(sample) else { throw writer.error ?? FixtureError.unsupported("append audio") }
                chunkIndex += 1
            } catch {
                fail(error)
                return
            }
        }
        if chunkIndex >= audioChunks {
            finish(audioInput)
        }
    }

    /// Момент кадра — один отсчёт посередине.
    private func feedStillImageTime() {
        guard continuation != nil, let stillImageTime else { return }
        let input = stillImageTime.assetWriterInput
        guard !finished.contains(ObjectIdentifier(input)), input.isReadyForMoreMediaData else { return }
        let timescale = CMTimeScale(options.frameRate)
        let range = CMTimeRange(
            start: CMTime(value: CMTimeValue(frameCount / 2), timescale: timescale),
            duration: CMTime(value: 1, timescale: timescale))
        guard stillImageTime.append(LivePhotoTrack.group(at: range)) else {
            fail(writer.error ?? FixtureError.unsupported("append still-image-time"))
            return
        }
        finish(input)
    }

    private func finish(_ input: AVAssetWriterInput) {
        guard finished.insert(ObjectIdentifier(input)).inserted else { return }
        input.markAsFinished()
        if finished.count == inputs.count {
            continuation?.resume()
            continuation = nil
        }
    }

    private func fail(_ error: any Error) {
        writer.cancelWriting()
        continuation?.resume(throwing: error)
        continuation = nil
    }
}

/// Дорожка метаданных видео Live Photo с моментом кадра.
enum LivePhotoTrack {
    static let stillImageTimeKey = "com.apple.quicktime.still-image-time"

    static func makeAdaptor() throws -> AVAssetWriterInputMetadataAdaptor {
        let specification: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/\(stillImageTimeKey)",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8
                as String,
        ]
        var format: CMFormatDescription?
        let status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault, metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [specification] as CFArray, formatDescriptionOut: &format)
        guard status == noErr, let format else { throw FixtureError.unsupported("still-image-time: \(status)") }
        let input = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
        return AVAssetWriterInputMetadataAdaptor(assetWriterInput: input)
    }

    static func group(at timeRange: CMTimeRange) -> AVTimedMetadataGroup {
        let item = AVMutableMetadataItem()
        item.keySpace = .quickTimeMetadata
        item.key = stillImageTimeKey as NSString
        item.value = 0 as NSNumber
        item.dataType = kCMMetadataBaseDataType_SInt8 as String
        return AVTimedMetadataGroup(items: [item], timeRange: timeRange)
    }
}

public enum FixtureError: Error {
    case unsupported(String)
}

/// Кадры: градиент + шум. Четыре варианта шума повторяются по кругу — соседние кадры различаются,
/// поэтому кодировщик тратит почти весь заданный битрейт, как на реальной съёмке.
private struct FrameSource {
    let width: Int
    let height: Int
    let isTenBit: Bool
    /// Плоскости яркости (UInt8 или UInt16 на отсчёт) для каждого варианта.
    let lumaVariants: [[UInt8]]
    let chroma: [UInt8]

    init(width: Int, height: Int, isTenBit: Bool) {
        self.width = width
        self.height = height
        self.isTenBit = isTenBit
        let bytesPerSample = isTenBit ? 2 : 1
        var random = SplitMix64(seed: UInt64(width * height))
        var variants: [[UInt8]] = []
        for _ in 0..<4 {
            var plane = [UInt8](repeating: 0, count: width * height * bytesPerSample)
            plane.withUnsafeMutableBytes { raw in
                if isTenBit {
                    let samples = raw.bindMemory(to: UInt16.self)
                    for row in 0..<height {
                        for column in 0..<width {
                            // 10 бит в старших разрядах 16-битного отсчёта, видеодиапазон 64…940.
                            let base = 64 + (column + row) * 700 / (width + height)
                            let value = base + Int(random.next() & 63)
                            samples[row * width + column] = UInt16(value) << 6
                        }
                    }
                } else {
                    let samples = raw.bindMemory(to: UInt8.self)
                    for row in 0..<height {
                        for column in 0..<width {
                            let base = 16 + (column + row) * 180 / (width + height)
                            samples[row * width + column] = UInt8(base + Int(random.next() & 31))
                        }
                    }
                }
            }
            variants.append(plane)
        }
        lumaVariants = variants
        // Цветность: плавный градиент, одинаковый во всех кадрах.
        var chroma = [UInt8](repeating: 0, count: width * (height / 2) * bytesPerSample)
        chroma.withUnsafeMutableBytes { raw in
            for row in 0..<(height / 2) {
                for column in stride(from: 0, to: width, by: 2) {
                    let cb = 64 + column * 128 / width
                    let cr = 192 - row * 128 / max(1, height / 2)
                    if isTenBit {
                        let samples = raw.bindMemory(to: UInt16.self)
                        samples[row * width + column] = UInt16(cb * 4) << 6
                        samples[row * width + column + 1] = UInt16(cr * 4) << 6
                    } else {
                        let samples = raw.bindMemory(to: UInt8.self)
                        samples[row * width + column] = UInt8(cb)
                        samples[row * width + column + 1] = UInt8(cr)
                    }
                }
            }
        }
        self.chroma = chroma
    }

    func makeBuffer(index: Int, pool: CVPixelBufferPool, isHDR: Bool) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { throw FixtureError.unsupported("CVPixelBuffer") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let bytesPerSample = isTenBit ? 2 : 1
        let rowBytes = width * bytesPerSample
        let planes = [(lumaVariants[index % lumaVariants.count], height), (chroma, height / 2)]
        for (plane, (source, rows)) in planes.enumerated() {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { continue }
            let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            source.withUnsafeBytes { bytes in
                for row in 0..<rows {
                    (base + row * stride).copyMemory(from: bytes.baseAddress! + row * rowBytes, byteCount: rowBytes)
                }
            }
        }
        let primaries = isHDR ? kCVImageBufferColorPrimaries_ITU_R_2020 : kCVImageBufferColorPrimaries_ITU_R_709_2
        let transfer =
            isHDR ? kCVImageBufferTransferFunction_ITU_R_2100_HLG : kCVImageBufferTransferFunction_ITU_R_709_2
        let matrix = isHDR ? kCVImageBufferYCbCrMatrix_ITU_R_2020 : kCVImageBufferYCbCrMatrix_ITU_R_709_2
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, primaries, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, transfer, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate)
        return buffer
    }
}

/// Стерео-синусоида 440 / 660 Гц, 16 бит, 48 кГц.
private struct AudioTone {
    static let sampleRate = 48_000.0
    static let chunk = 1024

    let format: CMAudioFormatDescription

    init() {
        var description = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2,
            mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format)
        self.format = format!
    }

    func makeSampleBuffer(chunk: Int) throws -> CMSampleBuffer {
        let frames = Self.chunk
        var samples = [Int16](repeating: 0, count: frames * 2)
        for frame in 0..<frames {
            let time = Double(chunk * frames + frame) / Self.sampleRate
            samples[frame * 2] = Int16(sin(2 * .pi * 440 * time) * 8000)
            samples[frame * 2 + 1] = Int16(sin(2 * .pi * 660 * time) * 8000)
        }
        let length = samples.count * MemoryLayout<Int16>.size
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let block else { throw FixtureError.unsupported("CMBlockBuffer") }
        samples.withUnsafeBytes { bytes in
            _ = CMBlockBufferReplaceDataBytes(
                with: bytes.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: length)
        }
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: frames,
            presentationTimeStamp: CMTime(value: CMTimeValue(chunk * frames), timescale: CMTimeScale(Self.sampleRate)),
            packetDescriptions: nil, sampleBufferOut: &sample)
        guard let sample else { throw FixtureError.unsupported("CMSampleBuffer") }
        return sample
    }
}

/// Быстрый детерминированный генератор: фикстуры одинаковые от запуска к запуску.
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Случайное число 0…1.
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}
