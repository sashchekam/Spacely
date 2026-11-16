import AVFoundation
import Foundation
import SpacelyCore

/// Параметры исходного видео, прочитанные из дорожек `AVAsset` (сканер их не знает).
struct VideoSourceInfo: Hashable, Sendable {
    var duration: Double
    /// Размер кадра до применения `preferredTransform`.
    var pixelWidth: Int
    var pixelHeight: Int
    var preferredTransform: CGAffineTransform
    var frameRate: Double?
    /// Битрейт видеодорожки, бит/с; `nil` — неизвестен (например, у композиции замедленного видео).
    var videoBitrate: Int?
    var colorPrimaries: String?
    var transferFunction: String?
    var yCbCrMatrix: String?
    var isHDR: Bool
    var audio: AudioInfo?
    var fileSize: Int64

    struct AudioInfo: Hashable, Sendable {
        var formatID: AudioFormatID
        var sampleRate: Double
        var channels: Int
        /// Бит/с; `nil` — неизвестен.
        var bitrate: Int?

        var isAAC: Bool {
            [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2, kAudioFormatMPEG4AAC_LD]
                .contains(formatID)
        }
    }

    /// Вход для расчёта целевых параметров в `SpacelyCore`.
    var videoSource: VideoSource {
        VideoSource(
            pixelWidth: pixelWidth, pixelHeight: pixelHeight, duration: duration, fileSize: fileSize,
            frameRate: frameRate, videoBitrate: videoBitrate,
            audioBitrate: audio.map { $0.bitrate } ?? 0,
            isHDR: isHDR)
    }

    /// Цветовые свойства исходника в формате `AVVideoColorPropertiesKey`; `nil` — исходник не размечен.
    var colorProperties: [String: String]? {
        guard let colorPrimaries, let transferFunction, let yCbCrMatrix else { return nil }
        return [
            AVVideoColorPrimariesKey: colorPrimaries,
            AVVideoTransferFunctionKey: transferFunction,
            AVVideoYCbCrMatrixKey: yCbCrMatrix,
        ]
    }
}

extension VideoSourceInfo {
    static let hdrTransferFunctions: Set<String> = [
        AVVideoTransferFunction_ITU_R_2100_HLG, AVVideoTransferFunction_SMPTE_ST_2084_PQ,
    ]

    /// Прочитать параметры; файл без видеодорожки или нечитаемый — `CompressionError.unreadableSource`.
    static func load(from asset: AVAsset, fileSize: Int64) async throws -> VideoSourceInfo {
        do {
            let duration = try await asset.load(.duration).seconds
            guard duration.isFinite, duration > 0,
                let track = try await asset.loadTracks(withMediaType: .video).first
            else { throw CompressionError.unreadableSource }

            let (naturalSize, transform) = try await track.load(.naturalSize, .preferredTransform)
            let (frameRate, dataRate) = try await track.load(.nominalFrameRate, .estimatedDataRate)
            let (formats, characteristics) = try await track.load(.formatDescriptions, .mediaCharacteristics)
            let format = formats.first
            func extensionValue(_ key: CFString) -> String? {
                format.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: key) as? String }
            }
            let transferFunction = extensionValue(kCMFormatDescriptionExtension_TransferFunction)

            var info = VideoSourceInfo(
                duration: duration,
                pixelWidth: Int(naturalSize.width.rounded()),
                pixelHeight: Int(naturalSize.height.rounded()),
                preferredTransform: transform,
                frameRate: frameRate > 0 ? Double(frameRate) : nil,
                videoBitrate: dataRate > 0 ? Int(dataRate) : nil,
                colorPrimaries: extensionValue(kCMFormatDescriptionExtension_ColorPrimaries),
                transferFunction: transferFunction,
                yCbCrMatrix: extensionValue(kCMFormatDescriptionExtension_YCbCrMatrix),
                isHDR: characteristics.contains(.containsHDRVideo)
                    || transferFunction.map(hdrTransferFunctions.contains) == true,
                audio: nil,
                fileSize: fileSize
            )
            guard info.pixelWidth > 0, info.pixelHeight > 0 else { throw CompressionError.unreadableSource }

            if let audioTrack = try await preferredAudioTrack(of: asset) {
                let (audioFormats, audioRate) = try await audioTrack.load(.formatDescriptions, .estimatedDataRate)
                if let description = audioFormats.first
                    .flatMap({ CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee })
                {
                    info.audio = AudioInfo(
                        formatID: description.mFormatID,
                        sampleRate: description.mSampleRate,
                        channels: Int(description.mChannelsPerFrame),
                        bitrate: audioRate > 0 ? Int(audioRate) : nil)
                }
            }
            return info
        } catch let error as CompressionError {
            throw error
        } catch {
            // AVFoundation сообщает об отмене своей ошибкой — отличаем её по состоянию задачи.
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            throw CompressionError.unreadableSource
        }
    }

    /// Звуковая дорожка для результата: включённая AAC, иначе первая включённая, иначе первая.
    ///
    /// У видео с пространственным звуком iPhone бывает несколько дорожек; результат — одна дорожка
    /// не больше стерео (см. `EncodingSettings.audio`).
    static func preferredAudioTrack(of asset: AVAsset) async throws -> AVAssetTrack? {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        var enabled: [AVAssetTrack] = []
        for track in tracks where try await track.load(.isEnabled) {
            enabled.append(track)
        }
        for track in enabled {
            let formats = try await track.load(.formatDescriptions)
            let formatID = formats.first.flatMap {
                CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mFormatID
            }
            if let formatID, AudioInfo(formatID: formatID, sampleRate: 0, channels: 0, bitrate: nil).isAAC {
                return track
            }
        }
        return enabled.first ?? tracks.first
    }
}
