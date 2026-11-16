import Testing

@testable import SpacelyCore

/// Запасная оценка размера оригинала сверяется с цифрами Apple из «Настройки → Камера → Видеозапись».
struct OriginalSizeEstimateTests {
    let tuning = CompressionTuning.default

    func video(_ width: Int, _ height: Int, seconds: Double) -> Int64? {
        tuning.estimatedOriginalSize(
            kind: .video, photoFormat: nil, pixelWidth: width, pixelHeight: height, duration: seconds)
    }

    func photo(_ format: PhotoFormat, _ width: Int, _ height: Int) -> Int64? {
        tuning.estimatedOriginalSize(
            kind: .photo, photoFormat: format, pixelWidth: width, pixelHeight: height, duration: 0)
    }

    @Test func fullHDMinuteIsAbout60MB() throws {
        let size = try #require(video(1920, 1080, seconds: 60))
        #expect((58_000_000...62_000_000).contains(size))
    }

    @Test func fourKMinuteIsAbout170MB() throws {
        let size = try #require(video(3840, 2160, seconds: 60))
        #expect((160_000_000...180_000_000).contains(size))
    }

    @Test func portraitVideoEqualsLandscape() {
        #expect(video(1080, 1920, seconds: 30) == video(1920, 1080, seconds: 30))
    }

    @Test func photosByFormat() throws {
        let heic = try #require(photo(.heic, 4032, 3024))
        #expect((2_000_000...3_000_000).contains(heic))
        let proRAW = try #require(photo(.raw, 8064, 6048))
        #expect((70_000_000...85_000_000).contains(proRAW))
        let jpeg = try #require(photo(.jpeg, 4032, 3024))
        #expect(jpeg > heic)
    }

    @Test func unknownWithoutFrameOrDuration() {
        #expect(video(1920, 1080, seconds: 0) == nil)
        #expect(video(0, 0, seconds: 60) == nil)
        #expect(photo(.heic, 0, 3024) == nil)
    }

    @Test func missingFormatUsesOther() {
        let unknown = tuning.estimatedOriginalSize(
            kind: .photo, photoFormat: nil, pixelWidth: 1000, pixelHeight: 1000, duration: 0)
        #expect(unknown == photo(.other, 1000, 1000))
    }
}
