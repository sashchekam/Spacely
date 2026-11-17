import CoreLocation
import Foundation
import LibraryWriter
import PhotoCompressor
import PhotoLibrary
import Photos
import SpacelyCore
import TestSupport
import Testing
import VideoCompressor

/// Загрузка оригинала, запись результата и перенос метаданных на настоящей галерее симулятора.
///
/// Запуск: `scripts/sim.sh integration [-o 17.0]` — выдаёт доступ к галерее, гоняет эти тесты
/// и удаляет созданные ими файлы (`LibraryDeletionUITests`).
@Suite(.serialized, .timeLimit(.minutes(2)))
struct LibraryIntegrationTests {
    let directory: URL
    let loader = PhotoKitOriginalLoader()
    let writer = PhotoKitLibraryWriter()

    /// Дата и место в «Фото» отличаются от записанных в файл фикстуры (`MediaFixtures.location`):
    /// так видно, что переносятся значения из «Фото», а не из файла.
    static let creationDate = Date(timeIntervalSince1970: 1_556_712_000)  // 01.05.2019 12:00 UTC
    static let saintPetersburg = CLLocation(latitude: 59.9386, longitude: 30.3141)

    init() throws {
        try TestLibrary.requireFullAccess()
        directory = try MediaFixtures.makeDirectory()
    }

    func originalOptions(
        filename: String, favorite: Bool = true, hidden: Bool = false, albums: [String] = []
    ) -> TestLibrary.AssetOptions {
        TestLibrary.AssetOptions(
            originalFilename: filename,
            creationDate: Self.creationDate,
            latitude: Self.saintPetersburg.coordinate.latitude,
            longitude: Self.saintPetersburg.coordinate.longitude,
            isFavorite: favorite,
            isHidden: hidden,
            albumIDs: albums
        )
    }

    /// Загрузить оригинал, сжать и сохранить — как это будет делать очередь.
    func compressAndSave(
        _ originalID: String, kind: MediaKind, settings: CompressionSettings = CompressionSettings()
    ) async throws -> (assetID: String, file: CompressedFile) {
        let original = try await loader.loadOriginal(
            of: originalID, into: directory.appending(path: "originals"), allowsDownload: false,
            includesPairedVideo: false, progress: { _ in })
        let compressor: any MediaCompressor =
            kind == .video
            ? VideoCompressor(outputDirectory: directory) : PhotoCompressor(outputDirectory: directory)
        let outcome = try await compressor.compress(
            CompressionInput(fileURL: original.fileURL, settings: settings, timeline: original.timeline)
        ) { _ in }
        guard case .compressed(let file) = outcome else { throw TestFailure("Не сжалось: \(outcome)") }
        let assetID = try await writer.save(
            SaveRequest(
                fileURL: file.url, kind: kind, originalAssetID: originalID,
                removesLocation: settings.removesLocation))
        TestLibrary.register(assetID)
        return (assetID, file)
    }

    func resource(of asset: PHAsset) throws -> PHAssetResource {
        try #require(PHAssetResource.assetResources(for: asset).first)
    }

    // MARK: - Загрузка оригинала

    @Test func loadsPhotoOriginalByteForByte() async throws {
        let file = try MediaFixtures.photo(in: directory)
        let id = try await TestLibrary.createAsset(
            from: file, kind: .photo, options: originalOptions(filename: "IMG_0001.JPG"))

        let loaded = try await loader.loadOriginal(
            of: id, into: directory.appending(path: "loaded"), allowsDownload: false, includesPairedVideo: true,
            progress: { _ in })

        #expect(loaded.fileURL.pathExtension == "jpeg")
        #expect(try Data(contentsOf: loaded.fileURL) == Data(contentsOf: file))
        // Не Live Photo — парного видео нет, даже если его просили.
        #expect(loaded.pairedVideoURL == nil)
    }

    @Test func loadsVideoOriginalByteForByte() async throws {
        let file = try await MediaFixtures.video(in: directory)
        let id = try await TestLibrary.createAsset(
            from: file, kind: .video, options: originalOptions(filename: "IMG_0002.MOV"))

        let loaded = try await loader.loadOriginal(
            of: id, into: directory.appending(path: "loaded"), allowsDownload: false, includesPairedVideo: false,
            progress: { _ in })

        #expect(loaded.fileURL.pathExtension.lowercased() == "mov")
        #expect(try Data(contentsOf: loaded.fileURL) == Data(contentsOf: file))
        #expect(loaded.timeline == nil)
    }

    @Test func loadsLivePhotoWithPairedVideo() async throws {
        let identifier = UUID().uuidString
        let photo = try MediaFixtures.photo(.init(livePhotoIdentifier: identifier), in: directory)
        let video = try await MediaFixtures.video(.init(duration: 2, livePhotoIdentifier: identifier), in: directory)
        let id = try await TestLibrary.createAsset(
            from: photo, kind: .photo, pairedVideo: video, options: originalOptions(filename: "IMG_0008.JPG"))
        let asset = try #require(TestLibrary.asset(id))
        try #require(asset.mediaSubtypes.contains(.photoLive), "«Фото» не собрали пару в Live Photo")

        let item = try #require(await PhotoKitLibrary().items(for: [id]).first)
        #expect(item.traits.contains(.livePhoto))
        let photoSize = try CompressionWorkspace.fileSize(of: photo)
        let videoSize = try CompressionWorkspace.fileSize(of: video)
        #expect(item.pairedVideoSize == videoSize)
        #expect(item.fileSize == photoSize + videoSize)

        let loaded = try await loader.loadOriginal(
            of: id, into: directory.appending(path: "loaded"), allowsDownload: false, includesPairedVideo: true,
            progress: { _ in })
        #expect(try Data(contentsOf: loaded.fileURL) == Data(contentsOf: photo))
        let pairedVideo = try #require(loaded.pairedVideoURL)
        #expect(try Data(contentsOf: pairedVideo) == Data(contentsOf: video))

        let still = try await loader.loadOriginal(
            of: id, into: directory.appending(path: "still"), allowsDownload: false, includesPairedVideo: false,
            progress: { _ in })
        #expect(still.pairedVideoURL == nil)
    }

    @Test func missingAssetIsReported() async throws {
        await #expect(throws: LibraryError.assetNotFound) {
            try await loader.loadOriginal(
                of: "00000000-0000-0000-0000-000000000000/L0/001", into: directory, allowsDownload: true,
                includesPairedVideo: false, progress: { _ in })
        }
    }

    // MARK: - Перенос метаданных

    @Test func photoKeepsMetadataFromPhotos() async throws {
        let albumA = try await TestLibrary.album(named: "Spacely Tests A")
        let albumB = try await TestLibrary.album(named: "Spacely Tests B")
        let original = try await TestLibrary.createAsset(
            from: try MediaFixtures.photo(in: directory), kind: .photo,
            options: originalOptions(filename: "IMG_0003.JPG", albums: [albumA, albumB]))

        let (id, file) = try await compressAndSave(original, kind: .photo)

        let asset = try #require(TestLibrary.asset(id))
        #expect(asset.mediaType == .image)
        try expectSameDate(asset)
        try expectLocation(asset, near: Self.saintPetersburg)
        #expect(asset.isFavorite)
        #expect(!asset.isHidden)
        #expect(TestLibrary.albumIDs(containing: asset).isSuperset(of: [albumA, albumB]))
        let resource = try resource(of: asset)
        #expect(resource.uniformTypeIdentifier == "public.heic")
        #expect(resource.originalFilename == "IMG_0003.HEIC")
        // Файл переехал в галерею, а не скопирован.
        #expect(!FileManager.default.fileExists(atPath: file.url.path()))
        // Оригинал не тронут: его удаляет пакетное удаление в конце.
        #expect(TestLibrary.asset(original) != nil)
    }

    @Test func videoKeepsMetadataFromPhotos() async throws {
        let album = try await TestLibrary.album(named: "Spacely Tests A")
        let original = try await TestLibrary.createAsset(
            from: try await MediaFixtures.video(in: directory), kind: .video,
            options: originalOptions(filename: "IMG_0004.MOV", albums: [album]))

        let (id, file) = try await compressAndSave(original, kind: .video)

        let asset = try #require(TestLibrary.asset(id))
        #expect(asset.mediaType == .video)
        try expectSameDate(asset)
        try expectLocation(asset, near: Self.saintPetersburg)
        #expect(asset.isFavorite)
        #expect(!asset.isHidden)
        #expect(TestLibrary.albumIDs(containing: asset).contains(album))
        #expect(abs(asset.duration - 1) < 0.3)
        let resource = try resource(of: asset)
        #expect(resource.uniformTypeIdentifier == "com.apple.quicktime-movie")
        #expect(resource.originalFilename == "IMG_0004.MOV")
        #expect(!FileManager.default.fileExists(atPath: file.url.path()))
    }

    /// Пока альбом «Скрытые» заблокирован (по умолчанию с iOS 16), PhotoKit не отдаёт скрытые файлы вовсе —
    /// даже с `includeHiddenAssets`: сканер их не видит, сжимать нечего. Если альбом открыт, признак переносится.
    @Test func hiddenOriginalIsInvisibleOrStaysHidden() async throws {
        let original = try await TestLibrary.createAsset(
            from: try MediaFixtures.photo(in: directory), kind: .photo,
            options: originalOptions(filename: "IMG_0007.JPG", hidden: true))

        guard TestLibrary.asset(original) != nil else {
            await #expect(throws: LibraryError.assetNotFound) {
                try await loader.loadOriginal(
                    of: original, into: directory, allowsDownload: false, includesPairedVideo: false,
                    progress: { _ in })
            }
            return
        }
        let (id, _) = try await compressAndSave(original, kind: .photo)
        let asset = try #require(TestLibrary.asset(id))
        #expect(asset.isHidden)
    }

    @Test(arguments: [MediaKind.photo, .video])
    func removesLocationWhenAsked(kind: MediaKind) async throws {
        let file =
            kind == .video
            ? try await MediaFixtures.video(in: directory) : try MediaFixtures.photo(in: directory)
        let original = try await TestLibrary.createAsset(
            from: file, kind: kind, options: originalOptions(filename: kind == .video ? "IMG_0005.MOV" : "IMG_0005.JPG")
        )
        var settings = CompressionSettings()
        settings.removesLocation = true

        let (id, _) = try await compressAndSave(original, kind: kind, settings: settings)

        let asset = try #require(TestLibrary.asset(id))
        #expect(asset.location == nil)
        try expectSameDate(asset)
    }

    @Test func plainOriginalStaysPlain() async throws {
        var options = originalOptions(filename: "IMG_0006.JPG", favorite: false)
        options.latitude = nil
        options.longitude = nil
        let original = try await TestLibrary.createAsset(
            from: try MediaFixtures.photo(MediaFixtures.PhotoOptions(hasLocation: false), in: directory),
            kind: .photo, options: options)

        let (id, _) = try await compressAndSave(original, kind: .photo)

        let asset = try #require(TestLibrary.asset(id))
        #expect(!asset.isFavorite)
        #expect(!asset.isHidden)
        #expect(asset.location == nil)
        #expect(TestLibrary.albumIDs(containing: asset).isEmpty)
        try expectSameDate(asset)
    }

    @Test func savingWithoutOriginalFails() async throws {
        let file = try MediaFixtures.photo(in: directory)
        await #expect(throws: LibraryError.assetNotFound) {
            try await writer.save(
                SaveRequest(fileURL: file, kind: .photo, originalAssetID: "00000000-0000-0000-0000-000000000000/L0/001")
            )
        }
        // Файл остаётся у вызывающего — его удаляет очередь.
        #expect(FileManager.default.fileExists(atPath: file.path()))
    }

    /// Нечего удалять — нет и системного диалога (иначе тест повис бы до таймаута).
    @Test func deletingMissingAssetsShowsNoDialog() async throws {
        try await writer.deleteAssets(withIDs: [])
        try await writer.deleteAssets(withIDs: ["00000000-0000-0000-0000-000000000000/L0/001"])
    }

    // MARK: - Проверки

    func expectSameDate(_ asset: PHAsset, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let date = try #require(asset.creationDate, sourceLocation: sourceLocation)
        #expect(abs(date.timeIntervalSince(Self.creationDate)) < 1, sourceLocation: sourceLocation)
    }

    func expectLocation(
        _ asset: PHAsset, near expected: CLLocation, sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let location = try #require(asset.location, sourceLocation: sourceLocation)
        #expect(location.distance(from: expected) < 10, sourceLocation: sourceLocation)
    }
}
