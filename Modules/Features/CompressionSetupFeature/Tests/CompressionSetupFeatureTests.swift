import ComposableArchitecture
import Foundation
import SpacelyCore
import TestSupport
import Testing

@testable import CompressionSetupFeature

@MainActor
struct CompressionSetupFeatureTests {
    nonisolated static let big = MediaItem.sampleVideo(id: "big", fileSize: 800_000_000)
    nonisolated static let small = MediaItem.sampleVideo(id: "small", duration: 30, fileSize: 200_000_000)
    nonisolated static let library: [MediaItem] = [
        small, big,
        .sampleVideo(id: "slowmo", traits: .slowMotion),
        .sampleVideo(id: "done", traits: .compressedBySpacely),
        .samplePhoto(id: "photo"),
    ]

    @Test func takesDefaultSelectionOfCategoryLargestFirst() async {
        let store = TestStore(initialState: CompressionSetupFeature.State(category: .videos)) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .upToDate, items: Self.library))
                    continuation.finish()
                }
            }
        }

        await store.send(.task)
        await store.receive(\.itemsLoaded) {
            $0.items = [Self.big, Self.small]
        }
        #expect(store.state.estimate.originalSize == 1_000_000_000)
        #expect(store.state.estimate.estimatedSize < 1_000_000_000)
    }

    @Test func startEnqueuesItemsWithSettingsAndSaveMode() async {
        let enqueued = LockIsolated<(items: [MediaItem], saveMode: SaveMode)?>(nil)
        var state = CompressionSetupFeature.State(category: .videos, items: [Self.big])
        state.saveMode = .copy
        let store = TestStore(initialState: state) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.compressionQueue.enqueue = { items, settings, saveMode in
                enqueued.setValue((items, saveMode))
                return CompressionBatch(id: UUID(), createdAt: .now, settings: settings, saveMode: saveMode, jobs: [])
            }
        }

        await store.send(.startButtonTapped) {
            $0.isStarting = true
        }
        await store.receive(\.delegate.started)
        #expect(enqueued.value?.items == [Self.big])
        #expect(enqueued.value?.saveMode == .copy)
    }

    @Test func busyQueueShowsMessage() async {
        let store = TestStore(initialState: CompressionSetupFeature.State(category: .videos, items: [Self.big])) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.compressionQueue.enqueue = { _, _, _ in throw CompressionQueueError.batchInProgress }
        }

        await store.send(.startButtonTapped) {
            $0.isStarting = true
        }
        await store.receive(\.startFailed) {
            $0.isStarting = false
            $0.errorMessage = "Сначала завершите текущее сжатие"
        }
    }

    /// Маршрут `compress/<категория>`: самые крупные рекомендуемые, не больше `CompressionRules.maxBatchSize`.
    @Test func routeTakesAtMostBatchSizeOfLargestFiles() async {
        let videos = (1...CompressionRules.maxBatchSize + 2).map {
            MediaItem.sampleVideo(id: "v\($0)", fileSize: 300_000_000 + Int64($0) * 100_000_000)
        }
        let store = TestStore(initialState: CompressionSetupFeature.State(category: .videos)) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .upToDate, items: videos))
                    continuation.finish()
                }
            }
        }

        await store.send(.task)
        await store.receive(\.itemsLoaded) {
            $0.items = Array(videos.reversed().prefix(CompressionRules.maxBatchSize))
        }
    }

    @Test func tooManyFilesShowsMessage() async {
        let store = TestStore(initialState: CompressionSetupFeature.State(category: .videos, items: [Self.big])) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.compressionQueue.enqueue = { _, _, _ in throw CompressionQueueError.tooManyFiles }
        }

        await store.send(.startButtonTapped) {
            $0.isStarting = true
        }
        await store.receive(\.startFailed) {
            $0.isStarting = false
            $0.errorMessage = "За раз можно сжать не больше 10 файлов"
        }
    }

    @Test func nothingToStartWithoutItems() async {
        let store = TestStore(initialState: CompressionSetupFeature.State(category: .videos, items: [])) {
            CompressionSetupFeature()
        }
        await store.send(.startButtonTapped)
    }

    /// Ручной выбор: файлы ищутся у сканера по `localIdentifier`; не найденные к концу сканирования — счётчик.
    @Test func manualSelectionWaitsForScannerAndCountsMissing() async {
        let store = TestStore(initialState: CompressionSetupFeature.State(assetIDs: ["small", "missing", "big"])) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .scanning(processed: 1, total: 5), items: [Self.small]))
                    continuation.yield(LibraryScan(phase: .upToDate, items: Self.library))
                    continuation.finish()
                }
            }
        }

        await store.send(.task)
        await store.receive(\.itemsLoaded) {
            $0.items = [Self.small, Self.big]
            $0.missingCount = 1
        }
        #expect(!store.state.followsBrowserSelection)
    }

    @Test func presetChangesForecastAndKeepsCodec() async {
        var state = CompressionSetupFeature.State(category: .videos, items: [Self.big, Self.small])
        state.settings.video.codec = .h264
        let store = TestStore(initialState: state) { CompressionSetupFeature() }
        let balanced = store.state.estimate

        await store.send(.presetTapped(.maximum)) {
            $0.settings.apply(.maximum)
        }
        #expect(store.state.settings.video.codec == .h264)
        #expect(store.state.settings.preset == .maximum)
        #expect(store.state.estimate.estimatedSize < balanced.estimatedSize)
        #expect(store.state.estimate == store.state.estimate(for: .maximum))
    }

    @Test func restrictedFilesAreSkippedAndWarningsCounted() {
        var state = CompressionSetupFeature.State(
            items: [
                Self.big, .sampleVideo(id: "hdr", traits: .hdr), .sampleVideo(id: "slowmo", traits: .slowMotion),
                .sampleProRAW(id: "raw"), .samplePhoto(id: "live", traits: .livePhoto),
            ])
        // Live Photo и замедленные очередь берёт; не берёт только GIF.
        #expect(state.acceptedItems.map(\.id) == ["big", "hdr", "slowmo", "raw", "live"])
        #expect(state.skipped.isEmpty)
        #expect(state.kind == nil)
        #expect(state.rawCount == 1)
        #expect(state.slowMotionCount == 1)
        #expect(state.hdrToSDRCount == 0)

        state.settings.video.codec = .h264
        #expect(state.hdrToSDRCount == 1)

        state.items?.append(.samplePhoto(id: "gif", format: .gif))
        #expect(state.skipped.map(\.restriction) == [.unsupportedFormat])
        #expect(state.skipped.first?.count == 1)
    }

    @Test func browserSelectionReplacesItems() async {
        let store = TestStore(initialState: CompressionSetupFeature.State(category: .videos, items: [Self.big])) {
            CompressionSetupFeature()
        }
        #expect(store.state.followsBrowserSelection)
        await store.send(.itemsChanged([Self.big, Self.small])) {
            $0.items = [Self.big, Self.small]
        }
    }

    @Test func resetRestoresUserDefaults() async {
        var state = CompressionSetupFeature.State(category: .videos, items: [Self.big])
        state.settings.video.resolution = .qHD
        state.settings.removesLocation = true
        let store = TestStore(initialState: state) { CompressionSetupFeature() }
        await store.send(.resetAdvancedButtonTapped) {
            $0.settings = CompressionSettings()
        }
    }

    @Test func cancelDismisses() async {
        let dismissed = LockIsolated(false)
        let store = TestStore(initialState: CompressionSetupFeature.State()) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.dismiss = DismissEffect { dismissed.setValue(true) }
        }
        await store.send(.cancelButtonTapped)
        #expect(dismissed.value)
    }
}
