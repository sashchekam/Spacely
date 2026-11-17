import AVFoundation
import Foundation
import Photos
import SpacelyCore
import TestSupport
import Testing

@testable import PhotoLibrary

struct AssetMetadataTests {
    typealias Resource = AssetMetadata.Resource

    func metadata(
        _ mediaType: PHAssetMediaType = .image,
        subtypes: PHAssetMediaSubtype = [],
        source: PHAssetSourceType = .typeUserLibrary,
        size: (Int, Int) = (4032, 3024),
        duration: TimeInterval = 0,
        resources: [Resource]
    ) -> AssetMetadata {
        AssetMetadata(
            localIdentifier: "asset/L0/001",
            mediaType: mediaType,
            mediaSubtypes: subtypes,
            sourceType: source,
            pixelWidth: size.0,
            pixelHeight: size.1,
            duration: duration,
            creationDate: Date(timeIntervalSince1970: 1_700_000_000),
            resources: resources
        )
    }

    @Test func heicPhoto() throws {
        let item = try #require(
            MediaItem(
                metadata(resources: [Resource(type: .photo, uniformTypeIdentifier: "public.heic", fileSize: 2_500_000)])
            )
        )
        #expect(item.id == "asset/L0/001")
        #expect(item.kind == .photo)
        #expect(item.photoFormat == .heic)
        #expect(item.fileSize == 2_500_000)
        #expect(!item.isFileSizeEstimated)
        #expect(item.duration == 0)
        #expect(item.traits == [])
        #expect(item.category == .photos)
        #expect(item.creationDate == Date(timeIntervalSince1970: 1_700_000_000))
    }

    @Test func livePhotoCountsPairedVideo() throws {
        let item = try #require(
            MediaItem(
                metadata(
                    subtypes: .photoLive,
                    resources: [
                        Resource(type: .photo, uniformTypeIdentifier: "public.heic", fileSize: 2_500_000),
                        Resource(
                            type: .pairedVideo, uniformTypeIdentifier: "com.apple.quicktime-movie", fileSize: 3_000_000),
                    ])))
        #expect(item.fileSize == 5_500_000)
        #expect(item.pairedVideoSize == 3_000_000)
        #expect(item.primaryFileSize == 2_500_000)
        #expect(item.photoFormat == .heic)
        #expect(item.traits == .livePhoto)
    }

    @Test func proRAWIsRecognizedByUTI() throws {
        let item = try #require(
            MediaItem(
                metadata(
                    size: (8064, 6048),
                    resources: [
                        Resource(type: .photo, uniformTypeIdentifier: "com.adobe.raw-image", fileSize: 75_000_000)
                    ]
                ))
        )
        #expect(item.photoFormat == .raw)
        #expect(item.category == .raw)
    }

    @Test func pngScreenshot() throws {
        let item = try #require(
            MediaItem(
                metadata(
                    subtypes: .photoScreenshot, size: (1179, 2556),
                    resources: [Resource(type: .photo, uniformTypeIdentifier: "public.png", fileSize: 2_000_000)]
                ))
        )
        #expect(item.traits == .screenshot)
        #expect(item.category == .screenshots)
    }

    @Test func editedVideoUsesOriginalResource() throws {
        let item = try #require(
            MediaItem(
                metadata(
                    .video, size: (3840, 2160), duration: 61.5,
                    resources: [
                        Resource(
                            type: .video, uniformTypeIdentifier: "com.apple.quicktime-movie", fileSize: 400_000_000),
                        Resource(
                            type: .fullSizeVideo, uniformTypeIdentifier: "com.apple.quicktime-movie",
                            fileSize: 300_000_000),
                        Resource(
                            type: .adjustmentData, uniformTypeIdentifier: "com.apple.photos.adjustment", fileSize: 2_000
                        ),
                    ]
                ))
        )
        #expect(item.kind == .video)
        #expect(item.photoFormat == nil)
        #expect(item.duration == 61.5)
        #expect(item.fileSize == 400_000_000)
        #expect(item.traits == .edited)
        #expect(item.category == .videos)
    }

    @Test(arguments: [
        (PHAssetMediaSubtype.videoHighFrameRate, MediaTraits.slowMotion),
        (.videoCinematic, .cinematic),
        (.spatialMedia, .spatial),
        (.photoLive, .livePhoto),
    ])
    func subtypeBecomesTrait(subtype: PHAssetMediaSubtype, trait: MediaTraits) throws {
        let item = try #require(
            MediaItem(
                metadata(
                    .video, subtypes: subtype, duration: 10,
                    resources: [
                        Resource(type: .video, uniformTypeIdentifier: "com.apple.quicktime-movie", fileSize: 10_000_000)
                    ]
                ))
        )
        #expect(item.traits == trait)
    }

    /// `photoHDR` — старый режим съёмки «HDR», а не HDR-изображение: признак `hdr` сканер не ставит.
    @Test func photoHDRSubtypeIsNotHDRTrait() throws {
        let item = try #require(
            MediaItem(
                metadata(
                    subtypes: .photoHDR,
                    resources: [Resource(type: .photo, uniformTypeIdentifier: "public.jpeg", fileSize: 3_000_000)]
                ))
        )
        #expect(!item.traits.contains(.hdr))
    }

    @Test func cloudSharedIsSharedAlbum() throws {
        let item = try #require(
            MediaItem(
                metadata(
                    source: .typeCloudShared,
                    resources: [Resource(type: .photo, uniformTypeIdentifier: "public.jpeg", fileSize: 1_000_000)]
                ))
        )
        #expect(item.traits == .sharedAlbum)
    }

    @Test func unknownSizeFallsBackToEstimate() throws {
        let item = try #require(
            MediaItem(
                metadata(
                    .video, size: (1920, 1080), duration: 60,
                    resources: [
                        Resource(type: .video, uniformTypeIdentifier: "com.apple.quicktime-movie", fileSize: nil)
                    ]
                ))
        )
        #expect(item.isFileSizeEstimated)
        #expect(
            item.fileSize
                == CompressionTuning.default.estimatedOriginalSize(
                    kind: .video, photoFormat: nil, pixelWidth: 1920, pixelHeight: 1080, duration: 60))
    }

    @Test func missingResourcesGiveUnknownFormatAndEstimate() throws {
        let item = try #require(MediaItem(metadata(resources: [])))
        #expect(item.photoFormat == .other)
        #expect(item.isFileSizeEstimated)
        #expect(item.fileSize > 0)
    }

    @Test func gifHasNoCategory() throws {
        let item = try #require(
            MediaItem(
                metadata(resources: [
                    Resource(type: .photo, uniformTypeIdentifier: "com.compuserve.gif", fileSize: 3_000_000)
                ])
            ))
        #expect(item.photoFormat == .gif)
        #expect(item.category == nil)
    }

    @Test func audioIsSkipped() {
        #expect(MediaItem(metadata(.audio, resources: [])) == nil)
    }
}

struct LibraryAccessTests {
    @Test(arguments: [
        (PHAuthorizationStatus.notDetermined, LibraryAccess.notDetermined),
        (.authorized, .full),
        (.limited, .limited),
        (.denied, .denied),
        (.restricted, .restricted),
    ])
    func mapsAuthorizationStatus(status: PHAuthorizationStatus, access: LibraryAccess) {
        #expect(LibraryAccess(status) == access)
    }

    @Test func onlyFullAndLimitedCanRead() {
        #expect(LibraryAccess.allCases.filter(\.canRead) == [.full, .limited])
    }
}

/// Загрузчик оригинала без PhotoKit: выбор ресурса и разбор ошибок. Загрузка на настоящей галерее —
/// `SpacelyIntegrationTests`.
struct OriginalLoaderTests {
    @Test func editedPhotoLoadsRenderedVersion() {
        let types: [PHAssetResourceType] = [.photo, .adjustmentData, .fullSizePhoto]
        #expect(PhotoKitOriginalLoader.currentPhotoResourceType(among: types) == .fullSizePhoto)
    }

    @Test func plainPhotoLoadsOriginal() {
        #expect(PhotoKitOriginalLoader.currentPhotoResourceType(among: [.photo, .pairedVideo]) == .photo)
        #expect(PhotoKitOriginalLoader.currentPhotoResourceType(among: [.alternatePhoto]) == .alternatePhoto)
        #expect(PhotoKitOriginalLoader.currentPhotoResourceType(among: [.video]) == nil)
    }

    @Test func iCloudOnlyOriginalNeedsDownload() {
        let error = NSError(
            domain: PHPhotosError.errorDomain, code: PHPhotosError.Code.networkAccessRequired.rawValue)
        #expect(PhotoKitOriginalLoader.loadError(error) as? LibraryError == .downloadRequired)
    }

    @Test func cancelledRequestBecomesCancellation() {
        let photos = NSError(domain: PHPhotosError.errorDomain, code: PHPhotosError.Code.userCancelled.rawValue)
        let cocoa = NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        #expect(PhotoKitOriginalLoader.loadError(photos) is CancellationError)
        #expect(PhotoKitOriginalLoader.loadError(cocoa) is CancellationError)
    }

    @Test func otherErrorsKeepTheirType() {
        #expect(PhotoKitOriginalLoader.loadError(LibraryError.assetNotFound) as? LibraryError == .assetNotFound)
        #expect(
            PhotoKitOriginalLoader.loadError(CompressionError.unsupportedFormat) as? CompressionError
                == .unsupportedFormat)
        let network = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        guard case .loadFailed = PhotoKitOriginalLoader.loadError(network) as? LibraryError else {
            Issue.record("Ожидалась loadFailed")
            return
        }
    }

    @Test func requestCancelledBeforeStartIsCancelledOnStart() {
        let cancelled = LockedValues()
        let request = PhotoKitRequest { cancelled.append(Double($0)) }
        request.cancel()
        #expect(cancelled.all.isEmpty)
        request.started(7)
        #expect(cancelled.all == [7])
        request.cancel()
        #expect(cancelled.all == [7])
        #expect(request.isCancelled)
    }

    @Test func requestCancelledAfterStart() {
        let cancelled = LockedValues()
        let request = PhotoKitRequest { cancelled.append(Double($0)) }
        request.started(3)
        #expect(!request.isCancelled)
        request.cancel()
        request.cancel()
        #expect(cancelled.all == [3])
    }
}

struct LivePhotoAndSlowMotionLoaderTests {
    @Test func pairedVideoOfCurrentVersion() {
        typealias Loader = PhotoKitOriginalLoader
        #expect(
            Loader.currentPairedVideoResourceType(among: [.photo, .pairedVideo], playsAsLivePhoto: true) == .pairedVideo
        )
        #expect(
            Loader.currentPairedVideoResourceType(
                among: [.photo, .pairedVideo, .adjustmentData, .fullSizePhoto, .fullSizePairedVideo],
                playsAsLivePhoto: true) == .fullSizePairedVideo)
        // Live выключен в правке — «Фото» показывают статичный кадр.
        #expect(Loader.currentPairedVideoResourceType(among: [.photo, .pairedVideo], playsAsLivePhoto: false) == nil)
        #expect(Loader.currentPairedVideoResourceType(among: [.photo], playsAsLivePhoto: true) == nil)
    }

    @Test func slowMotionCompositionIsDescribed() async throws {
        let directory = try MediaFixtures.makeDirectory()
        let source = try await MediaFixtures.video(.init(duration: 1, codec: .h264), in: directory)
        let file = AVURLAsset(url: source)
        let composition = AVMutableComposition()
        for mediaType in [AVMediaType.video, .audio] {
            let sourceTrack = try #require(try await file.loadTracks(withMediaType: mediaType).first)
            let track = try #require(
                composition.addMutableTrack(withMediaType: mediaType, preferredTrackID: kCMPersistentTrackID_Invalid))
            try track.insertTimeRange(
                CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 1)), of: sourceTrack, at: .zero)
            // Вторая половина замедлена вчетверо.
            track.scaleTimeRange(
                CMTimeRange(start: CMTime(value: 1, timescale: 2), duration: CMTime(value: 1, timescale: 2)),
                toDuration: CMTime(value: 2, timescale: 1))
        }

        let described = try #require(VideoTimeline.described(composition))
        #expect(described.sourceURL.standardizedFileURL == source.standardizedFileURL)
        #expect(described.timeline.tracks.count == 2)
        #expect(described.timeline.isRetimed)
        let video = try #require(described.timeline.tracks.first)
        let videoTrackID = try await file.loadTracks(withMediaType: .video).first?.trackID
        #expect(video.sourceTrackID == videoTrackID)
        #expect(video.segments.map(\.target.duration.seconds) == [0.5, 2])
    }

    @Test func compositionOfSeveralFilesIsNotDescribed() async throws {
        let directory = try MediaFixtures.makeDirectory()
        let composition = AVMutableComposition()
        let track = try #require(
            composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        var end = CMTime.zero
        for _ in 0..<2 {
            let source = try await MediaFixtures.video(
                .init(duration: 0.5, codec: .h264, audioBitrate: nil), in: directory)
            // Ассет держим, пока дорожка вставляется: дорожка ссылается на него слабо.
            let file = AVURLAsset(url: source)
            let sourceTrack = try #require(try await file.loadTracks(withMediaType: .video).first)
            let range = try await sourceTrack.load(.timeRange)
            try withExtendedLifetime(file) {
                try track.insertTimeRange(range, of: sourceTrack, at: end)
            }
            end = end + range.duration
        }
        #expect(VideoTimeline.described(composition) == nil)
    }
}
