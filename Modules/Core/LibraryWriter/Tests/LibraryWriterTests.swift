import CoreLocation
import Foundation
import Photos
import SpacelyCore
import Testing

@testable import LibraryWriter

/// Правила переноса без PhotoKit. Перенос на настоящей галерее — `SpacelyIntegrationTests`.
struct TransferredMetadataTests {
    typealias Album = TransferredMetadata.Album

    let location = CLLocation(latitude: 55.7539, longitude: 37.6208)
    let date = Date(timeIntervalSince1970: 1_556_700_000)

    func metadata(albums: [Album] = [], removesLocation: Bool = false) -> TransferredMetadata {
        TransferredMetadata(
            creationDate: date, location: location, isFavorite: true, isHidden: true, albums: albums,
            removesLocation: removesLocation)
    }

    @Test func keepsDateLocationAndFlags() {
        let metadata = metadata()
        #expect(metadata.creationDate == date)
        #expect(metadata.location == location)
        #expect(metadata.isFavorite)
        #expect(metadata.isHidden)
    }

    @Test func removesLocationWhenAsked() {
        let metadata = metadata(removesLocation: true)
        #expect(metadata.location == nil)
        #expect(metadata.creationDate == date)
    }

    @Test func onlyRegularEditableAlbums() {
        let metadata = metadata(albums: [
            Album(id: "regular", isRegular: true, canAddAssets: true),
            Album(id: "synced", isRegular: false, canAddAssets: false),
            Album(id: "shared", isRegular: false, canAddAssets: true),
            Album(id: "read-only", isRegular: true, canAddAssets: false),
        ])
        #expect(metadata.albumIDs == ["regular"])
    }
}

struct ResultFilenameTests {
    @Test(arguments: [
        ("IMG_1234.JPG", "heic", "IMG_1234.HEIC"),
        ("IMG_1234.HEIC", "heic", "IMG_1234.HEIC"),
        ("IMG_1234.MOV", "mov", "IMG_1234.MOV"),
        ("IMG_1234.DNG", "heic", "IMG_1234.HEIC"),
        ("Screenshot 2026-01-01.png", "heic", "Screenshot 2026-01-01.heic"),
        ("clip.v2.mp4", "mov", "clip.v2.mov"),
        ("noextension", "heic", "noextension.HEIC"),
    ])
    func replacesExtension(original: String, resultExtension: String, expected: String) {
        #expect(ResultFilename.make(originalFilename: original, resultExtension: resultExtension) == expected)
    }

    @Test func unknownNameLetsPhotosChoose() {
        #expect(ResultFilename.make(originalFilename: nil, resultExtension: "heic") == nil)
        #expect(ResultFilename.make(originalFilename: "", resultExtension: "heic") == nil)
    }
}

struct DeletionErrorTests {
    @Test func declinedDialogIsRecognized() {
        let cocoa = NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
        let photos = NSError(domain: PHPhotosError.errorDomain, code: PHPhotosError.Code.userCancelled.rawValue)
        #expect(PhotoKitLibraryWriter.deletionError(cocoa) == .deletionDeclined)
        #expect(PhotoKitLibraryWriter.deletionError(photos) == .deletionDeclined)
    }

    @Test func otherErrorsFail() {
        let error = NSError(domain: PHPhotosError.errorDomain, code: PHPhotosError.Code.accessUserDenied.rawValue)
        guard case .deletionFailed = PhotoKitLibraryWriter.deletionError(error) else {
            Issue.record("Ожидалась deletionFailed")
            return
        }
    }
}
