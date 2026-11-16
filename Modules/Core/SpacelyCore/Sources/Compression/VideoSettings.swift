import Foundation

/// Параметры сжатия видео: пресет или «Дополнительно».
public struct VideoSettings: Codable, Hashable, Sendable {
    public var codec: VideoCodec
    public var resolution: VideoResolutionLimit
    public var bitrate: VideoBitrate
    public var frameRate: FrameRateLimit
    public var audio: AudioSetting

    public init(
        codec: VideoCodec,
        resolution: VideoResolutionLimit,
        bitrate: VideoBitrate,
        frameRate: FrameRateLimit,
        audio: AudioSetting
    ) {
        self.codec = codec
        self.resolution = resolution
        self.bitrate = bitrate
        self.frameRate = frameRate
        self.audio = audio
    }

    /// Значения пресетов из спецификации (стартовые, уточняются калибровкой на этапе 3).
    public init(preset: CompressionPreset) {
        switch preset {
        case .highQuality:
            self.init(
                codec: .hevc, resolution: .original, bitrate: .fractionOfSource(0.6),
                frameRate: .original, audio: .aac(bitsPerSecond: 192_000))
        case .balanced:
            self.init(
                codec: .hevc, resolution: .fullHD, bitrate: .bitsPerSecond(5_000_000),
                frameRate: .fps60, audio: .aac(bitsPerSecond: 128_000))
        case .maximum:
            self.init(
                codec: .hevc, resolution: .hd, bitrate: .bitsPerSecond(2_000_000),
                frameRate: .fps30, audio: .aac(bitsPerSecond: 96_000))
        }
    }
}

/// Кодек результата.
public enum VideoCodec: String, CaseIterable, Codable, Hashable, Sendable {
    /// HEVC (H.265): по умолчанию, сохраняет 10-бит HDR.
    case hevc
    /// H.264: совместимость со старыми устройствами и Android; HDR переводится в SDR.
    case h264

    public var title: LocalizedStringResource {
        switch self {
        case .hevc: LocalizedStringResource("HEVC", bundle: .module)
        case .h264: LocalizedStringResource("H.264", bundle: .module)
        }
    }
}

/// Ограничение разрешения. Видео вписывается в рамку стандартного кадра 16:9 в любой ориентации;
/// увеличение выше исходного запрещено.
public enum VideoResolutionLimit: String, CaseIterable, Codable, Hashable, Sendable {
    case original
    case uhd4K = "2160p"
    case fullHD = "1080p"
    case hd = "720p"
    case qHD = "540p"

    /// Рамка: длинная и короткая сторона; `nil` — исходное разрешение.
    public var boundingBox: (long: Int, short: Int)? {
        switch self {
        case .original: nil
        case .uhd4K: (3840, 2160)
        case .fullHD: (1920, 1080)
        case .hd: (1280, 720)
        case .qHD: (960, 540)
        }
    }

    public var title: LocalizedStringResource {
        switch self {
        case .original: LocalizedStringResource("Исходное", bundle: .module)
        case .uhd4K: LocalizedStringResource("4K", bundle: .module)
        case .fullHD: LocalizedStringResource("1080p", bundle: .module)
        case .hd: LocalizedStringResource("720p", bundle: .module)
        case .qHD: LocalizedStringResource("540p", bundle: .module)
        }
    }
}

/// Целевой битрейт видеодорожки.
public enum VideoBitrate: Codable, Hashable, Sendable {
    /// Доля битрейта исходника (пресет «Высокое качество»).
    case fractionOfSource(Double)
    /// Битрейт для кадра размером ровно с рамку `VideoResolutionLimit`;
    /// для меньшего кадра он уменьшается (см. `CompressionTuning.bitrateResolutionExponent`).
    case bitsPerSecond(Int)
}

/// Ограничение частоты кадров; увеличение выше исходной не происходит.
public enum FrameRateLimit: String, CaseIterable, Codable, Hashable, Sendable {
    case original
    case fps60 = "60"
    case fps30 = "30"
    case fps24 = "24"

    /// Максимальная частота кадров; `nil` — исходная.
    public var maxFramesPerSecond: Double? {
        switch self {
        case .original: nil
        case .fps60: 60
        case .fps30: 30
        case .fps24: 24
        }
    }

    public var title: LocalizedStringResource {
        switch self {
        case .original: LocalizedStringResource("Исходная", bundle: .module)
        case .fps60: LocalizedStringResource("60 кадр/с", bundle: .module)
        case .fps30: LocalizedStringResource("30 кадр/с", bundle: .module)
        case .fps24: LocalizedStringResource("24 кадр/с", bundle: .module)
        }
    }
}

/// Звуковая дорожка результата.
public enum AudioSetting: Codable, Hashable, Sendable {
    /// AAC с указанным битрейтом (не выше исходного).
    case aac(bitsPerSecond: Int)
    /// «Удалить звук».
    case removed
}
