import Foundation
import Testing

@testable import SpacelyCore

/// Значения пресетов — из таблиц спецификации.
struct CompressionSettingsTests {
    @Test func videoPresetsMatchSpecification() {
        let high = VideoSettings(preset: .highQuality)
        #expect(high.codec == .hevc)
        #expect(high.resolution == .original)
        #expect(high.bitrate == .fractionOfSource(0.6))
        #expect(high.frameRate == .original)
        #expect(high.audio == .aac(bitsPerSecond: 192_000))

        let balanced = VideoSettings(preset: .balanced)
        #expect(balanced.codec == .hevc)
        #expect(balanced.resolution == .fullHD)
        #expect(balanced.bitrate == .bitsPerSecond(5_000_000))
        #expect(balanced.frameRate == .fps60)
        #expect(balanced.audio == .aac(bitsPerSecond: 128_000))

        let maximum = VideoSettings(preset: .maximum)
        #expect(maximum.codec == .hevc)
        #expect(maximum.resolution == .hd)
        #expect(maximum.bitrate == .bitsPerSecond(2_000_000))
        #expect(maximum.frameRate == .fps30)
        #expect(maximum.audio == .aac(bitsPerSecond: 96_000))
    }

    @Test func photoPresetsMatchSpecification() {
        #expect(PhotoSettings(preset: .highQuality) == PhotoSettings(quality: 0.85, maxLongSide: nil))
        #expect(PhotoSettings(preset: .balanced) == PhotoSettings(quality: 0.7, maxLongSide: 4032))
        #expect(PhotoSettings(preset: .maximum) == PhotoSettings(quality: 0.5, maxLongSide: 2560))
    }

    @Test func defaultIsBalanced() {
        #expect(CompressionPreset.default == .balanced)
        #expect(CompressionSettings().preset == .balanced)
        #expect(CompressionSettings().keepsLivePhotos)
        #expect(!CompressionSettings().removesLocation)
    }

    @Test(arguments: CompressionPreset.allCases)
    func presetIsRecognized(preset: CompressionPreset) {
        #expect(CompressionSettings(preset: preset).preset == preset)
    }

    @Test func advancedChangeMakesCustomSettings() {
        var settings = CompressionSettings(preset: .balanced)
        settings.video.resolution = .hd
        #expect(settings.preset == nil)

        settings.apply(.maximum)
        #expect(settings.preset == .maximum)
    }

    /// Кодек — отдельный выбор: с H.264 пресет узнаётся, и при смене пресета кодек сохраняется.
    @Test func codecIsIndependentOfPreset() {
        var settings = CompressionSettings(preset: .balanced)
        settings.video.codec = .h264
        #expect(settings.preset == .balanced)

        settings.apply(.maximum)
        #expect(settings.preset == .maximum)
        #expect(settings.video.codec == .h264)
    }

    @Test func applyingPresetKeepsOtherOptions() {
        var settings = CompressionSettings()
        settings.removesLocation = true
        settings.keepsLivePhotos = false
        settings.apply(.highQuality)
        #expect(settings.removesLocation)
        #expect(!settings.keepsLivePhotos)
    }

    /// Настройки хранятся в очереди как JSON.
    @Test func codableRoundTrip() throws {
        var settings = CompressionSettings(preset: .highQuality)
        settings.video.audio = .removed
        settings.photo.maxLongSide = 1000
        settings.removesLocation = true
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(CompressionSettings.self, from: data) == settings)
    }
}
