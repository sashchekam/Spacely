import TestSupport
import Testing

@testable import SpacelyCore

struct SavingsEstimatorTests {
    let estimator = SavingsEstimator()

    @Test func fourK60Video() throws {
        let estimate = try #require(estimator.estimate(for: .sampleVideo()))
        #expect(estimate.originalSize == 400_000_000)
        #expect((35_000_000...40_000_000).contains(estimate.estimatedSize))
        #expect(estimate.savedFraction > 0.9)
        #expect(estimate.isWorthCompressing)
    }

    @Test func lowBitrateVideoIsNotWorthCompressing() throws {
        // 720p с битрейтом ≈2,2 Мбит/с — пресет почти ничего не даст.
        let item = MediaItem.sampleVideo(width: 1280, height: 720, duration: 60, fileSize: 16_500_000)
        let estimate = try #require(estimator.estimate(for: item))
        #expect(!estimate.isWorthCompressing)
    }

    @Test func proRAWSavesAnOrderOfMagnitude() throws {
        let estimate = try #require(estimator.estimate(for: .sampleProRAW()))
        #expect(estimate.estimatedSize * 10 < estimate.originalSize)
    }

    @Test func pngScreenshotSavesMost() throws {
        let estimate = try #require(estimator.estimate(for: .sampleScreenshot()))
        #expect(estimate.savedFraction > 0.5)
    }

    @Test func iPhoneHEICAtHighQualityIsNotWorthCompressing() throws {
        let high = SavingsEstimator(settings: CompressionSettings(preset: .highQuality))
        let estimate = try #require(high.estimate(for: .samplePhoto()))
        #expect(!estimate.isWorthCompressing)
    }

    @Test func strongerPresetSavesMore() throws {
        for item in [MediaItem.sampleVideo(), .samplePhoto(format: .jpeg, fileSize: 5_000_000), .sampleProRAW()] {
            let sizes = try CompressionPreset.allCases.map {
                try #require(SavingsEstimator(settings: CompressionSettings(preset: $0)).estimate(for: item))
                    .estimatedSize
            }
            #expect(sizes[0] >= sizes[1], "\(item.id)")
            #expect(sizes[1] >= sizes[2], "\(item.id)")
        }
    }

    @Test func estimateNeverExceedsOriginal() throws {
        // HEIC в более высоком качестве модель «раздувает» — прогноз ограничен оригиналом.
        let high = SavingsEstimator(settings: CompressionSettings(preset: .highQuality))
        let heic = MediaItem.samplePhoto(format: .heic)
        let estimate = try #require(high.estimate(for: heic))
        #expect(estimate.estimatedSize == heic.fileSize)
        #expect(estimate.savedBytes == 0)
        #expect(!estimate.isWorthCompressing)
    }

    @Test func jpegSavesMoreThanHEICOfSameSize() throws {
        let jpeg = try #require(estimator.estimate(for: .samplePhoto(format: .jpeg)))
        let heic = try #require(estimator.estimate(for: .samplePhoto(format: .heic)))
        #expect(jpeg.savedFraction > heic.savedFraction)
    }

    @Test func notCompressible() {
        #expect(estimator.estimate(for: .samplePhoto(format: .gif)) == nil)
        #expect(estimator.estimate(for: .sampleVideo(duration: 0)) == nil)
        #expect(estimator.estimate(for: .sampleVideo(fileSize: 0)) == nil)
    }

    @Test func worthCompressingThresholdIsTwentyPercent() {
        #expect(SavingsEstimate(originalSize: 100, estimatedSize: 80).isWorthCompressing)
        #expect(!SavingsEstimate(originalSize: 100, estimatedSize: 81).isWorthCompressing)
        #expect(!SavingsEstimate(originalSize: 0, estimatedSize: 0).isWorthCompressing)
    }

    @Test func estimateIsClamped() {
        let estimate = SavingsEstimate(originalSize: 100, estimatedSize: 150)
        #expect(estimate.estimatedSize == 100)
        #expect(estimate.savedBytes == 0)
        #expect(estimate.savedFraction == 0)
    }
}

struct CompressionRulesTests {
    @Test func ninetyPercentRule() {
        #expect(CompressionRules.isResultAccepted(originalSize: 1000, resultSize: 899))
        #expect(!CompressionRules.isResultAccepted(originalSize: 1000, resultSize: 900))
        #expect(!CompressionRules.isResultAccepted(originalSize: 1000, resultSize: 1200))
        #expect(!CompressionRules.isResultAccepted(originalSize: 1000, resultSize: 0))
        #expect(!CompressionRules.isResultAccepted(originalSize: 0, resultSize: 0))
    }
}
