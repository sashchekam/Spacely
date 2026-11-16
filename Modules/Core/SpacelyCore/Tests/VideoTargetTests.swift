import Foundation
import Testing

@testable import SpacelyCore

struct VideoTargetTests {
    /// Минута 4K60 с iPhone (≈400 МБ).
    let fourK60 = VideoSource(
        pixelWidth: 3840, pixelHeight: 2160, duration: 60, fileSize: 400_000_000, frameRate: 60)

    @Test func balancedFourK60MatchesSpecificationExample() throws {
        let target = try #require(VideoSettings(preset: .balanced).target(for: fourK60))
        #expect(target.pixelWidth == 1920)
        #expect(target.pixelHeight == 1080)
        #expect(target.videoBitrate == 5_000_000)
        #expect(target.audioBitrate == 128_000)
        #expect(target.maxFrameRate == nil)  // 60 к/с — не выше ограничения
        // Спецификация: ≈400 МБ → примерно 35–40 МБ.
        #expect((35_000_000...40_000_000).contains(target.estimatedFileSize))
    }

    @Test func portraitKeepsOrientation() throws {
        let portrait = VideoSource(pixelWidth: 2160, pixelHeight: 3840, duration: 10, fileSize: 60_000_000)
        let target = try #require(VideoSettings(preset: .balanced).target(for: portrait))
        #expect(target.pixelWidth == 1080)
        #expect(target.pixelHeight == 1920)
    }

    @Test func ultraWideFitsIntoBoundingBox() throws {
        let wide = VideoSource(pixelWidth: 3840, pixelHeight: 1600, duration: 10, fileSize: 60_000_000)
        let target = try #require(VideoSettings(preset: .balanced).target(for: wide))
        #expect(target.pixelWidth == 1920)
        #expect(target.pixelHeight == 800)
    }

    @Test func neverUpscales() throws {
        let hd = VideoSource(pixelWidth: 1280, pixelHeight: 720, duration: 10, fileSize: 20_000_000)
        let target = try #require(VideoSettings(preset: .balanced).target(for: hd))
        #expect(target.pixelWidth == 1280)
        #expect(target.pixelHeight == 720)
    }

    @Test func dimensionsAreEven() throws {
        let odd = VideoSource(pixelWidth: 3838, pixelHeight: 2158, duration: 10, fileSize: 60_000_000)
        let target = try #require(VideoSettings(preset: .maximum).target(for: odd))
        #expect(target.pixelWidth.isMultiple(of: 2))
        #expect(target.pixelHeight.isMultiple(of: 2))
        #expect(target.pixelWidth <= 1280 && target.pixelHeight <= 720)
    }

    @Test func smallerFrameGetsLowerBitrate() throws {
        // 720p при пресете «Сбалансированно» (5 Мбит/с для 1080p): битрейт уменьшается вместе с кадром.
        let hd = VideoSource(pixelWidth: 1280, pixelHeight: 720, duration: 60, fileSize: 75_000_000)
        let target = try #require(VideoSettings(preset: .balanced).target(for: hd))
        #expect(target.videoBitrate < 5_000_000)
        #expect(target.videoBitrate > 2_000_000)
    }

    @Test func bitrateNeverExceedsSource() throws {
        // 1080p с битрейтом ≈2 Мбит/с — ниже пресета.
        let lowBitrate = VideoSource(
            pixelWidth: 1920, pixelHeight: 1080, duration: 60, fileSize: 15_000_000,
            videoBitrate: 1_900_000, audioBitrate: 96_000)
        let target = try #require(VideoSettings(preset: .balanced).target(for: lowBitrate))
        #expect(target.videoBitrate == 1_900_000)
        #expect(target.audioBitrate == 96_000)
        #expect(target.estimatedFileSize <= lowBitrate.fileSize)
    }

    @Test(arguments: CompressionPreset.allCases)
    func estimateNeverExceedsSourceForAnyPreset(preset: CompressionPreset) throws {
        let sources = [
            fourK60,
            VideoSource(pixelWidth: 640, pixelHeight: 360, duration: 30, fileSize: 2_000_000),
            VideoSource(pixelWidth: 1920, pixelHeight: 1080, duration: 1, fileSize: 50_000),
        ]
        for codec in VideoCodec.allCases {
            var settings = VideoSettings(preset: preset)
            settings.codec = codec
            for source in sources {
                let target = try #require(settings.target(for: source))
                #expect(target.videoBitrate + (target.audioBitrate ?? 0) <= source.totalBitrate)
                #expect(target.pixelWidth <= source.pixelWidth)
                #expect(target.pixelHeight <= source.pixelHeight)
            }
        }
    }

    @Test func highQualityKeepsResolutionAndTakesSixtyPercent() throws {
        let source = VideoSource(
            pixelWidth: 3840, pixelHeight: 2160, duration: 60, fileSize: 400_000_000,
            videoBitrate: 50_000_000, audioBitrate: 256_000)
        let target = try #require(VideoSettings(preset: .highQuality).target(for: source))
        #expect(target.pixelWidth == 3840)
        #expect(target.pixelHeight == 2160)
        #expect(target.videoBitrate == 30_000_000)
        #expect(target.audioBitrate == 192_000)
        #expect(target.maxFrameRate == nil)
    }

    @Test func frameRateLimit() throws {
        let maximum = VideoSettings(preset: .maximum)
        #expect(try #require(maximum.target(for: fourK60)).maxFrameRate == 30)

        var at24 = fourK60
        at24.frameRate = 24
        #expect(try #require(maximum.target(for: at24)).maxFrameRate == nil)

        // Частота неизвестна (сканер) — ограничение остаётся, компрессор применит его при необходимости.
        var unknown = fourK60
        unknown.frameRate = nil
        #expect(try #require(maximum.target(for: unknown)).maxFrameRate == 30)
    }

    @Test func audioRemovedOrMissing() throws {
        var settings = VideoSettings(preset: .balanced)
        settings.audio = .removed
        #expect(try #require(settings.target(for: fourK60)).audioBitrate == nil)

        var silent = fourK60
        silent.audioBitrate = 0
        #expect(try #require(VideoSettings(preset: .balanced).target(for: silent)).audioBitrate == nil)
    }

    @Test func hdrPreservedInHEVCAndConvertedInH264() throws {
        var hdr = fourK60
        hdr.isHDR = true
        var settings = VideoSettings(preset: .balanced)
        let hevc = try #require(settings.target(for: hdr))
        #expect(hevc.preservesHDR)
        #expect(!hevc.convertsHDRToSDR)

        settings.codec = .h264
        let h264 = try #require(settings.target(for: hdr))
        #expect(!h264.preservesHDR)
        #expect(h264.convertsHDRToSDR)
        // H.264 нужен больший битрейт при том же качестве.
        #expect(h264.videoBitrate > hevc.videoBitrate)

        let sdr = try #require(settings.target(for: fourK60))
        #expect(!sdr.convertsHDRToSDR)
    }

    @Test func invalidSourceHasNoTarget() {
        let settings = VideoSettings(preset: .balanced)
        #expect(settings.target(for: VideoSource(pixelWidth: 1920, pixelHeight: 1080, duration: 0, fileSize: 1)) == nil)
        #expect(settings.target(for: VideoSource(pixelWidth: 0, pixelHeight: 0, duration: 10, fileSize: 1)) == nil)
        #expect(
            settings.target(for: VideoSource(pixelWidth: 1920, pixelHeight: 1080, duration: 10, fileSize: 0)) == nil)
    }
}
