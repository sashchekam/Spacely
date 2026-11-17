import CompressionQueue
import Foundation
import LibraryWriter
import Persistence
import PhotoCompressor
import PhotoLibrary
import Photos
import SpacelyCore
import TestSupport
import Testing
import VideoCompressor

/// Очередь целиком на настоящей галерее: метаданные из PhotoKit → загрузка оригинала → сжатие →
/// запись нового ассета → история. Удаление оригиналов показывает системный диалог — его проверяет
/// UI-тест `LibraryDeletionUITests`.
@Suite(.serialized, .timeLimit(.minutes(3)))
struct CompressionQueueIntegrationTests {
    let directory: URL

    init() throws {
        try TestLibrary.requireFullAccess()
        directory = try MediaFixtures.makeDirectory()
    }

    @Test func compressesPhotoAndVideoFromTheLibrary() async throws {
        let options = TestLibrary.AssetOptions(
            originalFilename: "IMG_0100.JPG", creationDate: LibraryIntegrationTests.creationDate)
        let photoID = try await TestLibrary.createAsset(
            from: try MediaFixtures.photo(in: directory), kind: .photo, options: options)
        var videoOptions = options
        videoOptions.originalFilename = "IMG_0101.MOV"
        let videoID = try await TestLibrary.createAsset(
            from: try await MediaFixtures.video(in: directory), kind: .video, options: videoOptions)
        // Метаданные — как их видит сканер.
        let items = await PhotoKitLibrary().items(for: [photoID, videoID])
        try #require(items.count == 2)

        let (queue, history) = try makeQueue()

        try await queue.enqueue(items, settings: CompressionSettings(), saveMode: .copy)
        let state = try await queue.finishedState()
        let batch = try #require(state.batch)
        for job in batch.jobs {
            if let resultID = job.resultAssetID {
                TestLibrary.register(resultID)
            }
        }

        #expect(batch.jobs.map(\.status) == [.completed, .completed], "\(batch.jobs.map(\.failureMessage))")
        let resultIDs = batch.jobs.compactMap(\.resultAssetID)
        let results = PHAsset.fetchAssets(withLocalIdentifiers: resultIDs, options: nil)
        #expect(results.count == 2)
        results.enumerateObjects { asset, _, _ in
            let interval = asset.creationDate?.timeIntervalSince(LibraryIntegrationTests.creationDate)
            #expect(interval.map { abs($0) < 1 } == true)
        }
        #expect(try await history.compressedAssetIDs() == Set(resultIDs))
        // Оригиналы в режиме «Копия» остаются.
        #expect(PHAsset.fetchAssets(withLocalIdentifiers: [photoID, videoID], options: nil).count == 2)
        // Временные файлы (копии оригиналов и результаты) не остаются.
        #expect(leftoverFiles().isEmpty)
    }

    /// Live Photo сжимается парой и остаётся Live Photo: «Фото» собирают пару по идентификатору в метаданных
    /// обоих файлов — его переносят компрессоры.
    @Test func compressesLivePhotoAsPair() async throws {
        let identifier = UUID().uuidString
        let options = TestLibrary.AssetOptions(
            originalFilename: "IMG_0102.JPG", creationDate: LibraryIntegrationTests.creationDate)
        let liveID = try await TestLibrary.createAsset(
            from: try MediaFixtures.photo(.init(livePhotoIdentifier: identifier), in: directory), kind: .photo,
            pairedVideo: try await MediaFixtures.video(
                .init(duration: 2, livePhotoIdentifier: identifier), in: directory),
            options: options)
        try #require(TestLibrary.asset(liveID)?.mediaSubtypes.contains(.photoLive) == true)
        let items = await PhotoKitLibrary().items(for: [liveID])
        try #require(items.first?.hasPairedVideo == true)

        let (queue, history) = try makeQueue()
        try await queue.enqueue(items, settings: CompressionSettings(), saveMode: .copy)
        let state = try await queue.finishedState()
        let job = try #require(state.batch?.jobs.first)
        if let resultID = job.resultAssetID {
            TestLibrary.register(resultID)
        }

        #expect(job.status == .completed, "\(String(describing: job.failureMessage))")
        let resultID = try #require(job.resultAssetID)
        let result = try #require(TestLibrary.asset(resultID))
        #expect(result.mediaSubtypes.contains(.photoLive))
        #expect(result.playbackStyle == .livePhoto)
        let resources = PHAssetResource.assetResources(for: result)
        #expect(Set(resources.map(\.type)).isSuperset(of: [.photo, .pairedVideo]))
        #expect(resources.first { $0.type == .photo }?.originalFilename == "IMG_0102.HEIC")
        #expect(resources.first { $0.type == .pairedVideo }?.originalFilename == "IMG_0102.MOV")
        #expect(try #require(job.resultSize) < job.originalSize)
        #expect(try await history.compressedAssetIDs() == [resultID])
        #expect(leftoverFiles().isEmpty)
    }

    // MARK: - Вспомогательное

    var workspace: URL { directory.appending(path: "Workspace", directoryHint: .isDirectory) }

    func makeQueue() throws -> (CompressionQueue, HistoryStore) {
        let container = try TestContainer.empty()
        let history = HistoryStore(modelContainer: container)
        let queue = CompressionQueue(
            modelContainer: container,
            history: history,
            services: CompressionQueue.Services(
                photoCompressor: PhotoCompressor(outputDirectory: workspace),
                videoCompressor: VideoCompressor(outputDirectory: workspace),
                loader: PhotoKitOriginalLoader(),
                writer: PhotoKitLibraryWriter(),
                activity: SilentActivity(),
                thermal: .normal
            ),
            configuration: CompressionQueue.Configuration(workspace: workspace)
        )
        return (queue, history)
    }

    /// Временные файлы (копии оригиналов и результаты), оставшиеся после пачки.
    func leftoverFiles() -> [URL] {
        FileManager.default.enumerator(at: workspace, includingPropertiesForKeys: nil)?
            .allObjects.compactMap { $0 as? URL }.filter { !$0.hasDirectoryPath } ?? []
    }
}

/// Без фоновой задачи и автоблокировки: тесты идут в процессе приложения.
private struct SilentActivity: QueueActivity {
    func begin(onExpiration: @escaping @Sendable () -> Void) { }
    func update(completed: Int, total: Int, fraction: Double) { }
    func end() { }
    func foregroundEvents() -> AsyncStream<Void> { AsyncStream { _ in } }
}

extension CompressionQueue {
    fileprivate func finishedState() async throws -> CompressionQueueState {
        for await state in updates() where state.status == .finished {
            return state
        }
        throw TestFailure("Очередь не завершила пачку")
    }
}
