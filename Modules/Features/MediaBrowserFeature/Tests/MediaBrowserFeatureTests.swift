import ComposableArchitecture
import Foundation
import SpacelyCore
import TestSupport
import Testing

@testable import MediaBrowserFeature

@MainActor
struct MediaBrowserFeatureTests {
    nonisolated static let big = MediaItem.sampleVideo(id: "big", fileSize: 800_000_000)
    nonisolated static let small = MediaItem.sampleVideo(id: "small", duration: 30, fileSize: 200_000_000)
    /// Замедленное — не выбирается по умолчанию, но выбрать вручную можно.
    nonisolated static let slowMotion = MediaItem.sampleVideo(id: "slowmo", traits: .slowMotion)
    /// Киноэффект — не выбирается по умолчанию, но выбрать вручную можно.
    nonisolated static let cinematic = MediaItem.sampleVideo(id: "cine", fileSize: 300_000_000, traits: .cinematic)
    nonisolated static let library: [MediaItem] = [small, slowMotion, big, cinematic, .samplePhoto(id: "photo")]

    /// Список видео после первой выдачи сканера.
    func loadedStore() async -> TestStoreOf<MediaBrowserFeature> {
        let store = TestStore(initialState: MediaBrowserFeature.State(category: .videos)) { MediaBrowserFeature() }
        await store.send(.scanUpdated(Self.library)) {
            $0.items = Self.library
        }
        await store.receive(\.entriesComputed) {
            $0.entries = IdentifiedArray(uniqueElements: Self.expectedEntries())
            $0.selection = ["big", "small"]
        }
        return store
    }

    static func expectedEntries(settings: UserSettings = UserSettings(), sort: MediaBrowserFeature.Sort = .savings)
        -> [MediaBrowserFeature.Entry]
    {
        MediaBrowserFeature.sorted(
            MediaBrowserFeature.entries(from: library, category: .videos, settings: settings), by: sort)
    }

    @Test func entriesAreSortedBySavingsAndDefaultSelectionIsRecommended() async {
        let store = await loadedStore()
        let entries = Array(store.state.entries ?? [])
        // Только видео, по экономии; пропущенные — вперемешку с рекомендуемыми.
        #expect(entries.map(\.id) == ["big", "slowmo", "cine", "small"])
        #expect(entries.allSatisfy { $0.restriction == nil })
        #expect(entries[1].reasons == [.slowMotion])
        #expect(entries[2].reasons == [.cinematic])
        #expect(store.state.isAllSelected)
        #expect(store.state.selectedItems == [Self.big, Self.small])
        #expect(store.state.recommendedSavings == store.state.selectedEstimate.savedBytes)
    }

    @Test func tapTogglesSelectionAndSkippedFileCanBeSelected() async {
        let store = await loadedStore()
        await store.send(.itemTapped(id: "cine")) {
            $0.isSelectionCustomized = true
            $0.selection = ["big", "small", "cine"]
        }
        await store.send(.itemTapped(id: "big")) {
            $0.selection = ["small", "cine"]
        }
        // Замедленное очередь сожмёт с эффектом замедления — его тоже можно выбрать.
        await store.send(.itemTapped(id: "slowmo")) {
            $0.selection = ["small", "cine", "slowmo"]
        }
    }

    @Test func selectAllTogglesRecommendedFiles() async {
        let store = await loadedStore()
        await store.send(.selectAllButtonTapped) {
            $0.isSelectionCustomized = true
            $0.selection = []
        }
        await store.send(.selectAllButtonTapped) {
            $0.selection = ["big", "small"]
        }
    }

    @Test func skippedFilterSelectsSkippedFiles() async {
        let store = await loadedStore()
        await store.send(.binding(.set(\.filter, .skipped))) {
            $0.filter = .skipped
        }
        #expect(store.state.visibleEntries.map(\.id) == ["slowmo", "cine"])
        #expect(!store.state.isAllSelected)
        await store.send(.selectAllButtonTapped) {
            $0.isSelectionCustomized = true
            $0.selection = ["big", "small", "slowmo", "cine"]
        }
    }

    @Test func sortingBySizeReordersEntries() async {
        let store = await loadedStore()
        await store.send(.binding(.set(\.sort, .size))) {
            $0.sort = .size
            $0.entries = IdentifiedArray(uniqueElements: Self.expectedEntries(sort: .size))
        }
        #expect(store.state.entries?.ids.elements == ["big", "slowmo", "cine", "small"])
    }

    @Test func compressSendsSelectedItemsInDisplayOrder() async {
        let store = await loadedStore()
        await store.send(.compressButtonTapped)
        await store.receive {
            guard case .delegate(.compress(.videos, let items)) = $0 else { return false }
            return items == [Self.big, Self.small]
        }
    }

    @Test func nothingToCompressWithoutSelection() async {
        let store = TestStore(initialState: MediaBrowserFeature.State(category: .raw)) { MediaBrowserFeature() }
        await store.send(.compressButtonTapped)
    }

    /// На бейдже — самая содержательная причина: результат сжатия показывается как «Уже сжато», даже если
    /// сжимать его снова невыгодно. Порядок покрывает все причины, иначе у файла пропадёт бейдж.
    @Test func badgeShowsMostInformativeReason() {
        let entry = MediaBrowserFeature.Entry(
            item: Self.small, estimate: nil, reasons: [.lowSavings, .alreadyCompressed])
        #expect(entry.primaryReason == .alreadyCompressed)
        #expect(Set(MediaBrowserFeature.Entry.reasonPriority) == Set(ExclusionReason.allCases))
        #expect(MediaBrowserFeature.Entry.reasonPriority.count == ExclusionReason.allCases.count)
    }

    @Test func compareMenuOpensComparison() async {
        let store = TestStore(initialState: MediaBrowserFeature.State(category: .videos)) { MediaBrowserFeature() }
        await store.send(.compareMenuTapped(id: "A"))
        await store.receive(\.delegate.compare, "A")
    }

    /// Пользователь отключил «Видео с киноэффектом» в настройках — файл становится рекомендуемым и выбирается,
    /// пока выбор не меняли вручную.
    @Test func settingsChangeRecomputesEntries() async {
        // Своё хранилище настроек: изменение не должно попасть в параллельные тесты.
        let state = withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            MediaBrowserFeature.State(category: .videos)
        }
        let store = TestStore(initialState: state) {
            MediaBrowserFeature()
        } withDependencies: {
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .upToDate, items: Self.library))
                }
            }
        }
        let task = await store.send(.task)
        await store.receive(\.scanUpdated) {
            $0.items = Self.library
        }
        await store.receive(\.entriesComputed) {
            $0.entries = IdentifiedArray(uniqueElements: Self.expectedEntries())
            $0.selection = ["big", "small"]
        }

        store.state.$settings.withLock { $0.exclusions.set(.cinematic, active: false) }
        var settings = UserSettings()
        settings.exclusions.set(.cinematic, active: false)
        await store.receive(\.settingsChanged)
        await store.receive(\.entriesComputed) {
            $0.entries = IdentifiedArray(uniqueElements: Self.expectedEntries(settings: settings))
            $0.selection = ["big", "small", "cine"]
        }
        await task.cancel()
    }
}
