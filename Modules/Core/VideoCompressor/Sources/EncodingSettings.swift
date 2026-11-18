import AVFoundation
import Foundation
import SpacelyCore
import VideoToolbox

/// Reader and writer settings for a source → target pair.
struct EncodingSettings {
    let source: VideoSourceInfo
    let target: VideoTarget
    /// `false` always re-encodes audio (a composition with retimed ranges).
    var allowsAudioPassthrough = true

    /// Keeps scrubbing in Photos fast.
    static let maxKeyFrameInterval: Double = 2

    // MARK: Video

    /// 10-bit is needed only to preserve HDR; otherwise decode to 8 bits.
    var isTenBit: Bool { target.preservesHDR }

    var isScaled: Bool { target.pixelWidth != source.pixelWidth || target.pixelHeight != source.pixelHeight }

    /// The reader decodes straight to the result size, so the writer doesn't scale.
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

    /// HEVC keeps the source colors (including HLG / PQ). H.264 from HDR converts to SDR BT.709: the writer converts
    /// HDR-tagged frames to these properties itself.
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
            // HDR without tags in the format description: assume HLG, like iPhone.
            return [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
        }
        return nil
    }

    // MARK: Audio

    enum Audio {
        case none
        /// Copied without re-encoding: AAC at or below the target bitrate.
        case passthrough
        case aac(bitrate: Int, sampleRate: Double, channels: Int)
    }

    var audio: Audio {
        guard let sourceAudio = source.audio, let bitrate = target.audioBitrate else { return .none }
        if allowsAudioPassthrough, sourceAudio.isAAC, let sourceBitrate = sourceAudio.bitrate, sourceBitrate <= bitrate
        {
            return .passthrough
        }
        // AAC-LC: up to 48 kHz and, for simplicity, at most stereo (multichannel audio is downmixed).
        let channels = min(max(sourceAudio.channels, 1), 2)
        let sampleRate = min(sourceAudio.sampleRate > 0 ? sourceAudio.sampleRate : 48_000, 48_000)
        // The encoder throws on bitrates outside the valid range.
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

    // MARK: Metadata

    /// Capture date, camera, software; location unless removal was requested. Only QuickTime keys are copied: `.mov`
    /// doesn't accept other key spaces.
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
        // `udta/©xyz` is the legacy QuickTime geotag; its identifier doesn't contain "location".
        return identifier == .quickTimeUserDataLocationISO6709
            || identifier.rawValue.localizedCaseInsensitiveContains("location")
    }
}
