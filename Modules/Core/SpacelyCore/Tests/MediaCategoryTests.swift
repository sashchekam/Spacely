import TestSupport
import Testing

@testable import SpacelyCore

struct MediaCategoryTests {
    @Test func largeVideosIsSubcategoryOfVideos() {
        #expect(MediaCategory.largeVideos.parent == .videos)
        #expect(MediaCategory.videos.parent == nil)
    }

    @Test(arguments: MediaCategory.allCases)
    func rawValueRoundTrips(category: MediaCategory) {
        #expect(MediaCategory(rawValue: category.rawValue) == category)
    }

    @Test func videoCategories() {
        #expect(MediaItem.sampleVideo(fileSize: 400_000_000).categories == [.videos])
        // The "over 500 MB" threshold is strict.
        #expect(MediaItem.sampleVideo(fileSize: 500_000_000).categories == [.videos])
        #expect(MediaItem.sampleVideo(fileSize: 500_000_001).categories == [.videos, .largeVideos])
        #expect(MediaItem.sampleVideo(fileSize: 2_000_000_000).belongs(to: .largeVideos))
    }

    @Test func photoCategories() {
        #expect(MediaItem.samplePhoto(format: .heic).category == .photos)
        #expect(MediaItem.samplePhoto(format: .jpeg).category == .photos)
        #expect(MediaItem.samplePhoto(format: .png).category == .photos)
        #expect(MediaItem.samplePhoto(format: .other).category == .photos)
        #expect(MediaItem.sampleScreenshot().category == .screenshots)
        #expect(MediaItem.sampleProRAW().category == .raw)
        #expect(MediaItem.sampleProRAW().categories == [.raw])
    }

    @Test func gifHasNoCategory() {
        let gif = MediaItem.samplePhoto(format: .gif)
        #expect(gif.category == nil)
        #expect(gif.categories.isEmpty)
    }

    static let utiCases: [(String, PhotoFormat)] = [
        ("public.heic", .heic),
        ("public.heif", .heic),
        ("public.jpeg", .jpeg),
        ("public.png", .png),
        ("com.adobe.raw-image", .raw),
        ("com.canon.cr2-raw-image", .raw),
        ("com.compuserve.gif", .gif),
        ("public.tiff", .other),
        ("unknown.type", .other),
    ]

    @Test(arguments: utiCases)
    func photoFormatFromUTI(identifier: String, format: PhotoFormat) {
        #expect(PhotoFormat(uniformTypeIdentifier: identifier) == format)
    }
}
