import AVFoundation
import Foundation
import SpacelyCore
import VideoToolbox

/// Настройки ридера и писателя для пары «исходник → цель».
struct EncodingSettings {
    let source: VideoSourceInfo
    let target: VideoTarget
    /// `false` — звук всегда перекодируется (композиция с замедленными участками).
    var allowsAudioPassthrough = true

    /// Ключевой кадр не реже чем раз в 2 с — чтобы перемотка в «Фото» оставалась быстрой.
    static let maxKeyFrameInterval: Double = 2

    // MARK: Видео

    /// 10-бит нужен только для сохранения HDR; в остальных случаях декодируем в 8 бит.
    var isTenBit: Bool { target.preservesHDR }

    var isScaled: Bool { target.pixelWidth != source.pixelWidth || target.pixelHeight != source.pixelHeight }

    /// Ридер сразу декодирует в размер результата — писателю не нужно масштабировать.
    var videoReaderSettings: [String: Any] {
        var settings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: isTenBit
                ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
                : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ]
        if isScaled {
            settings[kCVPixelBufferWidthKey as String] = target.pixelWidth
            settings[kCVPixelBufferHeightKey as String] = target.pixelHeight
        }
        return settings
    }

    var outputFrameRate: Double {
        let sourceRate = source.frameRate ?? 30
        return target.maxFrameRate.map { min($0, sourceRate) } ?? sourceRate
    }

    var videoWriterSettings: [String: Any] {
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: target.videoBitrate,
            AVVideoExpectedSourceFrameRateKey: outputFrameRate,
            AVVideoMaxKeyFrameIntervalDurationKey: Self.maxKeyFrameInterval,
            AVVideoAllowFrameReorderingKey: true,
        ]
        switch target.codec {
        case .hevc:
            compression[AVVideoProfileLevelKey] =
                (isTenBit ? kVTProfileLevel_HEVC_Main10_AutoLevel : kVTProfileLevel_HEVC_Main_AutoLevel) as String
        case .h264:
            compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
            compression[AVVideoH264EntropyModeKey] = AVVideoH264EntropyModeCABAC
        }
        var settings: [String: Any] = [
            AVVideoCodecKey: target.codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: target.pixelWidth,
            AVVideoHeightKey: target.pixelHeight,
            AVVideoCompressionPropertiesKey: compression,
        ]
        if let colorProperties {
            settings[AVVideoColorPropertiesKey] = colorProperties
        }
        return settings
    }

    /// HEVC сохраняет цвет исходника (в том числе HLG / PQ). H.264 из HDR — перевод в SDR BT.709:
    /// писатель сам конвертирует кадры, размеченные HDR, в указанные свойства.
    var colorProperties: [String: String]? {
        if target.convertsHDRToSDR {
            return [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ]
        }
        if let properties = source.colorProperties {
            return properties
        }
        if target.preservesHDR {
            // HDR без разметки в описании формата — считаем, что это HLG, как у iPhone.
            return [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        }
        return nil
    }

    // MARK: Звук

    enum Audio {
        case none
        /// Дорожка копируется без перекодирования: это AAC с битрейтом не выше целевого.
        case passthrough
        case aac(bitrate: Int, sampleRate: Double, channels: Int)
    }

    var audio: Audio {
        guard let sourceAudio = source.audio, let bitrate = target.audioBitrate else { return .none }
        if allowsAudioPassthrough, sourceAudio.isAAC, let sourceBitrate = sourceAudio.bitrate, sourceBitrate <= bitrate
        {
            return .passthrough
        }
        // AAC-LC: до 48 кГц и, для простоты, не больше стерео (многоканальный звук сводится).
        let channels = min(max(sourceAudio.channels, 1), 2)
        let sampleRate = min(sourceAudio.sampleRate > 0 ? sourceAudio.sampleRate : 48_000, 48_000)
        // Кодировщик бросает исключение на битрейтах вне допустимого диапазона.
        let clamped = min(max(bitrate, 32_000 * channels), 160_000 * channels)
        return .aac(bitrate: clamped, sampleRate: sampleRate, channels: channels)
    }

    func audioReaderSettings(sampleRate: Double, channels: Int) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVChannelLayoutKey: Self.channelLayout(channels: channels),
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
    }

    func audioWriterSettings(bitrate: Int, sampleRate: Double, channels: Int) -> [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVChannelLayoutKey: Self.channelLayout(channels: channels),
            AVEncoderBitRateKey: bitrate,
        ]
    }

    static func channelLayout(channels: Int) -> Data {
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = channels == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
        return Data(bytes: &layout, count: MemoryLayout<AudioChannelLayout>.size)
    }

    // MARK: Метаданные

    /// Метаданные файла: дата съёмки, камера, программа; геолокация — если её не просили удалить.
    /// Копируются только ключи QuickTime — остальные пространства имён `.mov` не принимает.
    static func metadata(_ items: [AVMetadataItem], removesLocation: Bool) -> [AVMetadataItem] {
        items.filter { item in
            guard item.keySpace == .quickTimeMetadata || item.keySpace == .quickTimeUserData else { return false }
            if removesLocation, isLocation(item) { return false }
            return true
        }
    }

    static func isLocation(_ item: AVMetadataItem) -> Bool {
        if item.commonKey == .commonKeyLocation { return true }
        guard let identifier = item.identifier else { return false }
        // `udta/©xyz` — геометка в старом формате QuickTime, слова «location» в идентификаторе нет.
        return identifier == .quickTimeUserDataLocationISO6709
            || identifier.rawValue.localizedCaseInsensitiveContains("location")
    }
}
