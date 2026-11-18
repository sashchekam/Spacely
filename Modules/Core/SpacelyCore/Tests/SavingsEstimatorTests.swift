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
        // 720p at ≈2.2 Mbit/s: the preset gains almost nothing.
        let item = MediaItem.sampleVideo(width: 1280, height: 720, duration: 60, fileSize: 16_500_000)
        let estimate = try #require(estimator.estimate(for: item))
        #expect(!estimate.isWorthCompressing)
    }

    @Test func livePhotoCountsPairedVideo() throws {
        let live = MediaItem.sampleLivePhoto()
        let still = try #require(estimator.estimate(for: .samplePhoto()))
        let pair = try #require(estimator.estimate(for: live))
        #expect(pair.originalSize == 5_500_000)
        // The paired video is compressed too: the pair's result is larger than the still's, but its video is smaller
        // than the source.
        #expect(pair.estimatedSize > still.estimatedSize)
        #expect(pair.estimatedSize - still.estimatedSize < live.pairedVideoSize)

        // Without "Keep Live Photos" the video isn't kept, so all of it counts as savings.
        var settings = CompressionSettings()
        settings.keepsLivePhotos = false
        let asStill = try #require(SavingsEstimator(settings: settings).estimate(for: live))
        #expect(asStill.estimatedSize == still.estimatedSize)
        #expect(asStill.savedBytes == still.savedBytes + live.pairedVideoSize)
    }

    @Test func pairedVideoSourceTakesFrameProportions() throws {
        let source = try #require(VideoSource(pairedVideoOf: .sampleLivePhoto()))
        #expect(source.pixelWidth == 1440 && source.pixelHeight == 1080)
        #expect(source.duration == 3)
        #expect(source.fileSize == 3_000_000)
        #expect(VideoSource(pairedVideoOf: .samplePhoto()) == nil)
    }

    @Test func comparisonFragmentSurroundsMoment() {
        #expect(ComparisonFrames.fragmentStart(around: 30, duration: 60) == 28.5)
        // Near the start and end of the video the clip hits the edge.
        #expect(ComparisonFrames.fragmentStart(around: 0.5, duration: 60) == 0)
        #expect(ComparisonFrames.fragmentStart(around: 59.5, duration: 60) == 57)
        // A video shorter than the clip starts at 0.
        #expect(ComparisonFrames.fragmentStart(around: 1, duration: 2) == 0)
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
        // The model inflates higher-quality HEIC, so the estimate is capped by the original.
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
