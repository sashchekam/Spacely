import Foundation

/// Что известно об исходном видео. Сканер знает только размер, длительность и разрешение;
/// компрессор (этап 3) дополняет данными дорожек из `AVAsset`.
public struct VideoSource: Hashable, Sendable {
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var duration: TimeInterval
    public var fileSize: Int64
    /// Частота кадров; `nil` — неизвестна.
    public var frameRate: Double?
    /// Битрейт видеодорожки, бит/с; `nil` — оценивается по размеру файла.
    public var videoBitrate: Int?
    /// Битрейт звука, бит/с: `nil` — неизвестен, 0 — звука нет.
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

    /// Парное видео Live Photo. Сканер знает только его размер: длительность, длинная сторона кадра
    /// и частота — типичные для iPhone (`CompressionTuning`), пропорции — как у кадра.
    /// `nil` — у файла нет парного видео.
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

    /// Средний битрейт файла целиком, бит/с.
    public var totalBitrate: Int {
        guard duration > 0 else { return 0 }
        return Int((Double(fileSize) * 8 / duration).rounded())
    }
}

/// Параметры кодирования для конкретного видео.
public struct VideoTarget: Hashable, Sendable {
    public var codec: VideoCodec
    /// Размер кадра до применения `preferredTransform` (ориентация сохраняется).
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Ограничение частоты кадров; `nil` — исходная.
    public var maxFrameRate: Double?
    /// Битрейт видеодорожки, бит/с. Не превышает исходный.
    public var videoBitrate: Int
    /// Битрейт AAC, бит/с; `nil` — без звука.
    public var audioBitrate: Int?
    /// Сохраняем 10-бит HDR (HLG / Dolby Vision) — только в HEVC.
    public var preservesHDR: Bool
    /// HDR переводится в SDR (H.264) — перед запуском нужно предупреждение.
    public var convertsHDRToSDR: Bool
    public var duration: TimeInterval

    /// Ожидаемый размер файла, байт.
    public var estimatedFileSize: Int64 {
        Int64((Double(videoBitrate + (audioBitrate ?? 0)) * duration / 8).rounded())
    }
}

extension VideoSettings {
    /// Целевые параметры: разрешение и битрейт не выше исходных, ориентация и пропорции сохраняются.
    /// `nil` — у файла нет длительности или размера кадра.
    public func target(for source: VideoSource, tuning: CompressionTuning = .default) -> VideoTarget? {
        guard source.duration > 0, source.fileSize > 0, source.pixelWidth > 0, source.pixelHeight > 0 else {
            return nil
        }
        let size = resolution.fit(width: source.pixelWidth, height: source.pixelHeight)

        // Битрейты дорожек исходника. Неизвестные оцениваются так, чтобы в сумме дать битрейт файла;
        // звук при этом занимает не больше половины.
        let total = source.totalBitrate
        let sourceAudio = source.audioBitrate ?? min(tuning.assumedSourceAudioBitrate, total / 2)
        let sourceVideo = max(1, source.videoBitrate ?? (total - sourceAudio))

        // Звук.
        let audioBitrate: Int? =
            switch audio {
            case .removed: nil
            case .aac(let bitsPerSecond): sourceAudio > 0 ? min(bitsPerSecond, sourceAudio) : nil
            }

        // Видео.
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
        // Итоговый битрейт никогда не превышает исходный.
        let videoBitrate = max(1, min(Int(desired.rounded()), sourceVideo))

        // Частота кадров: ограничение нужно, только если исходная выше (или неизвестна).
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
    /// Вписывает кадр в рамку с сохранением пропорций, без увеличения. Стороны чётные — так требуют кодеки.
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
