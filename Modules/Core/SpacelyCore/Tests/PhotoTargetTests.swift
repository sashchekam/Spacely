import Testing

@testable import SpacelyCore

struct PhotoTargetTests {
    @Test func longSideIsLimited() throws {
        let source = PhotoSource(pixelWidth: 8064, pixelHeight: 6048, fileSize: 75_000_000, format: .raw)
        let target = try #require(PhotoSettings(preset: .balanced).target(for: source))
        #expect(target.pixelWidth == 4032)
        #expect(target.pixelHeight == 3024)
        #expect(target.quality == 0.7)
        #expect(target.losesRAWCapabilities)
    }

    @Test func portraitLongSideIsHeight() throws {
        let source = PhotoSource(pixelWidth: 3024, pixelHeight: 4032, fileSize: 3_000_000, format: .jpeg)
        let target = try #require(PhotoSettings(preset: .maximum).target(for: source))
        #expect(target.pixelWidth == 1920)
        #expect(target.pixelHeight == 2560)
        #expect(!target.losesRAWCapabilities)
    }

    @Test func neverUpscales() throws {
        let source = PhotoSource(pixelWidth: 3000, pixelHeight: 2000, fileSize: 2_000_000, format: .jpeg)
        let target = try #require(PhotoSettings(preset: .balanced).target(for: source))
        #expect(target.pixelWidth == 3000)
        #expect(target.pixelHeight == 2000)
    }

    @Test func highQualityKeepsOriginalResolution() throws {
        let source = PhotoSource(pixelWidth: 8064, pixelHeight: 6048, fileSize: 75_000_000, format: .raw)
        let target = try #require(PhotoSettings(preset: .highQuality).target(for: source))
        #expect(target.pixelWidth == 8064)
        #expect(target.quality == 0.85)
    }

    @Test(arguments: CompressionPreset.allCases)
    func screenshotKeepsResolutionAndQualityAtLeast08(preset: CompressionPreset) throws {
        let source = PhotoSource(
            pixelWidth: 1290, pixelHeight: 2796, fileSize: 3_000_000, format: .png, isScreenshot: true)
        let target = try #require(PhotoSettings(preset: preset).target(for: source))
        #expect(target.pixelWidth == 1290)
        #expect(target.pixelHeight == 2796)
        #expect(target.quality >= 0.8)
        #expect(target.isScreenshot)
    }

    @Test func gifIsNotCompressed() {
        let gif = PhotoSource(pixelWidth: 500, pixelHeight: 500, fileSize: 1_000_000, format: .gif)
        #expect(PhotoSettings(preset: .balanced).target(for: gif) == nil)
    }

    @Test func estimateGrowsWithQualityAndResolution() throws {
        let source = PhotoSource(pixelWidth: 4032, pixelHeight: 3024, fileSize: 5_000_000, format: .jpeg)
        let sizes = try CompressionPreset.allCases.map {
            try #require(PhotoSettings(preset: $0).target(for: source)).estimatedFileSize(from: source)
        }
        // highQuality > balanced > maximum
        #expect(sizes[0] > sizes[1])
        #expect(sizes[1] > sizes[2])
    }

    @Test func estimateIsProportionalToOriginalSize() throws {
        // Размер оригинала отражает сложность снимка: вдвое больший JPEG того же кадра — вдвое больший прогноз.
        let small = PhotoSource(pixelWidth: 4032, pixelHeight: 3024, fileSize: 2_000_000, format: .jpeg)
        let large = PhotoSource(pixelWidth: 4032, pixelHeight: 3024, fileSize: 4_000_000, format: .jpeg)
        let settings = PhotoSettings(preset: .balanced)
        let smallSize = try #require(settings.target(for: small)).estimatedFileSize(from: small)
        let largeSize = try #require(settings.target(for: large)).estimatedFileSize(from: large)
        #expect(abs(largeSize - 2 * smallSize) <= 1)
    }

    @Test func downscaleShrinksLessThanArea() throws {
        // 24 Мп → 12 Мп: площадь вдвое меньше, размер — меньше чем вдвое.
        let source = PhotoSource(pixelWidth: 5712, pixelHeight: 4284, fileSize: 4_000_000, format: .heic)
        let full = try #require(PhotoSettings(quality: 0.7, maxLongSide: nil).target(for: source))
        let half = try #require(PhotoSettings(quality: 0.7, maxLongSide: 4032).target(for: source))
        let ratio = Double(half.estimatedFileSize(from: source)) / Double(full.estimatedFileSize(from: source))
        #expect(ratio > 0.5)
        #expect(ratio < 1)
    }
}
