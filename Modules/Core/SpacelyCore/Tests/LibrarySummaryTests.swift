import TestSupport
import Testing

@testable import SpacelyCore

struct LibrarySummaryTests {
    let estimator = SavingsEstimator()

    @Test func emptyLibraryHasAllCategoriesWithZeros() {
        let summary = LibrarySummary(items: [])
        #expect(summary.categories.map(\.category) == MediaCategory.allCases)
        #expect(summary.categories.allSatisfy { $0.itemCount == 0 && $0.selected.savedBytes == 0 })
        #expect(summary.selectedCount == 0)
        #expect(summary.selected.savedBytes == 0)
        #expect(summary == .empty)
    }

    @Test func largeVideoIsInBothCategoriesButCountedOnceInTotal() throws {
        let large = MediaItem.sampleVideo(id: "large", duration: 90, fileSize: 600_000_000)
        let normal = MediaItem.sampleVideo(id: "normal")
        let largeSaved = try #require(estimator.estimate(for: large)).savedBytes
        let normalSaved = try #require(estimator.estimate(for: normal)).savedBytes

        let summary = LibrarySummary(items: [large, normal])

        #expect(summary[.videos].itemCount == 2)
        #expect(summary[.videos].totalSize == 1_000_000_000)
        #expect(summary[.videos].selected.savedBytes == largeSaved + normalSaved)
        #expect(summary[.largeVideos].itemCount == 1)
        #expect(summary[.largeVideos].selected.savedBytes == largeSaved)
        #expect(summary.selectedCount == 2)
        #expect(summary.selected.savedBytes == largeSaved + normalSaved)
        #expect(summary.selected.originalSize == 1_000_000_000)
    }

    @Test func totalIsSumOfTopLevelCategories() {
        let summary = LibrarySummary(items: MediaItem.previewLibrary)
        let topLevel = summary.categories.filter { $0.category.parent == nil }
        #expect(summary.selected.savedBytes > 0)
        #expect(summary.selected.savedBytes == topLevel.reduce(0) { $0 + $1.selected.savedBytes })
        #expect(summary.selectedCount == topLevel.reduce(0) { $0 + $1.selectedCount })
    }

    @Test func excludedItemsAreCountedButNotSelected() {
        let items: [MediaItem] = [
            .sampleVideo(id: "slow-motion", traits: .slowMotion),
            .sampleVideo(id: "cinematic", traits: .cinematic),
            .sampleVideo(id: "compressed", traits: .compressedBySpacely),
            .samplePhoto(id: "shared", format: .jpeg, fileSize: 5_000_000, traits: .sharedAlbum),
            // 720p с низким битрейтом — «Не стоит сжимать».
            .sampleVideo(id: "low-savings", width: 1280, height: 720, duration: 60, fileSize: 16_500_000),
        ]
        let summary = LibrarySummary(items: items)

        #expect(summary[.videos].itemCount == 4)
        #expect(summary[.videos].totalSize == 1_216_500_000)
        #expect(summary[.videos].selectedCount == 0)
        #expect(summary[.photos].itemCount == 1)
        #expect(summary[.photos].selectedCount == 0)
        #expect(summary.selectedCount == 0)
        #expect(summary.selected.savedBytes == 0)
    }

    @Test func disabledExclusionSelectsItem() {
        let slowMotion = MediaItem.sampleVideo(id: "slow-motion", traits: .slowMotion)
        var exclusions = ExclusionSettings.default
        exclusions.activeReasons.remove(.slowMotion)

        #expect(LibrarySummary(items: [slowMotion]).selectedCount == 0)
        #expect(LibrarySummary(items: [slowMotion], exclusions: exclusions).selectedCount == 1)
    }

    @Test func gifIsNotInAnyCategory() {
        let summary = LibrarySummary(items: [.samplePhoto(format: .gif, fileSize: 3_000_000)])
        #expect(summary.categories.allSatisfy { $0.itemCount == 0 })
        #expect(summary.selectedCount == 0)
    }

    @Test func strongerPresetFreesMore() {
        let freed = CompressionPreset.allCases.map { preset in
            LibrarySummary(
                items: MediaItem.previewLibrary,
                estimator: SavingsEstimator(settings: CompressionSettings(preset: preset))
            ).selected.savedBytes
        }
        #expect(freed[0] <= freed[1])
        #expect(freed[1] <= freed[2])
    }
}

struct PreviewLibraryTests {
    /// Режим `--mock` должен показывать все категории и все причины исключения.
    @Test func coversAllCategoriesAndExclusionReasons() {
        let items = MediaItem.previewLibrary
        let summary = LibrarySummary(items: items)
        for category in MediaCategory.allCases {
            #expect(summary[category].selectedCount > 0, "\(category)")
        }
        let estimator = SavingsEstimator()
        let reasons = items.reduce(into: Set<ExclusionReason>()) { reasons, item in
            if let estimate = estimator.estimate(for: item) {
                reasons.formUnion(ExclusionReason.reasons(for: item, estimate: estimate))
            }
        }
        #expect(reasons == Set(ExclusionReason.allCases))
    }

    @Test func idsAreUniqueAndStable() {
        let ids = MediaItem.previewLibrary.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.contains("preview-video-1"))
    }
}
