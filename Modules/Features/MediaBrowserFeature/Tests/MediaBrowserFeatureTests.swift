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
        }
        return store
    }

    static func expectedEntries(settings: UserSettings = UserSettings(), sort: MediaBrowserFeature.Sort = .savings)
        -> [MediaBrowserFeature.Entry]
    {
        MediaBrowserFeature.sorted(
            MediaBrowserFeature.entries(from: library, category: .videos, settings: settings), by: sort)
    }

    @Test func entriesAreSortedBySavingsAndNothingIsSelected() async {
        let store = await loadedStore()
        let entries = Array(store.state.entries ?? [])
        // Только видео, по экономии; пропущенные — вперемешку с рекомендуемыми.
        #expect(entries.map(\.id) == ["big", "slowmo", "cine", "small"])
        #expect(entries.allSatisfy { $0.restriction == nil })
        #expect(entries[1].reasons == [.slowMotion])
        #expect(entries[2].reasons == [.cinematic])
        #expect(store.state.selection.isEmpty)
        #expect(store.state.selectAllAction == .select(["big", "small"], isAll: true))
        #expect(store.state.recommendedSavings > 0)
    }

    @Test func tapTogglesSelectionAndSkippedFileCanBeSelected() async {
        let store = await loadedStore()
        await store.send(.itemTapped(id: "cine")) {
            $0.selection = ["cine"]
        }
        await store.send(.itemTapped(id: "big")) {
            $0.selection = ["cine", "big"]
        }
        await store.send(.itemTapped(id: "big")) {
            $0.selection = ["cine"]
        }
        // Замедленное очередь сожмёт с эффектом замедления — его тоже можно выбрать.
        await store.send(.itemTapped(id: "slowmo")) {
            $0.selection = ["cine", "slowmo"]
        }
    }

    /// «Выбрать все» добавляет рекомендуемые к уже выбранным, «Снять выбор» снимает всё.
    @Test func selectAllAddsRecommendedThenDeselectsEverything() async {
        let store = await loadedStore()
        await store.send(.itemTapped(id: "cine")) {
            $0.selection = ["cine"]
        }
        await store.send(.selectAllButtonTapped) {
            $0.selection = ["cine", "big", "small"]
        }
        #expect(store.state.selectAllAction == .deselect)
        #expect(store.state.selectedEstimate.savedBytes > store.state.recommendedSavings)
        await store.send(.selectAllButtonTapped) {
            $0.selection = []
        }
    }

    @Test func skippedFilterSelectsSkippedFiles() async {
        let store = await loadedStore()
        await store.send(.binding(.set(\.filter, .skipped))) {
            $0.filter = .skipped
        }
        #expect(store.state.visibleEntries.map(\.id) == ["slowmo", "cine"])
        await store.send(.selectAllButtonTapped) {
            $0.selection = ["slowmo", "cine"]
        }
    }

    /// Не больше `CompressionRules.maxBatchSize` файлов: «Выбрать 10» добирает лучшие до лимита, касание
    /// сверх лимита показывает подсказку на 3 с (повторное касание продлевает её).
    @Test func selectionIsLimitedToBatchSize() async {
        let limit = CompressionRules.maxBatchSize
        // v1 — самое крупное, у него и наибольшая экономия.
        let videos = (1...limit + 2).map {
            MediaItem.sampleVideo(id: "v\($0)", fileSize: Int64(limit + 3 - $0) * 100_000_000)
        }
        let library = videos + [Self.slowMotion]
        let clock = TestClock()
        let store = TestStore(initialState: MediaBrowserFeature.State(category: .videos)) {
            MediaBrowserFeature()
        } withDependencies: {
            $0.continuousClock = clock
        }
        await store.send(.scanUpdated(library)) {
            $0.items = library
        }
        await store.receive(\.entriesComputed) {
            $0.entries = IdentifiedArray(
                uniqueElements: MediaBrowserFeature.sorted(
                    MediaBrowserFeature.entries(from: library, category: .videos, settings: UserSettings()),
                    by: .savings))
        }

        // Пропущенный файл выбран вручную — «Выбрать 10» добирает 9 лучших рекомендуемых.
        await store.send(.itemTapped(id: "slowmo")) {
            $0.selection = ["slowmo"]
        }
        let best = videos.prefix(limit - 1).map(\.id)
        #expect(store.state.selectAllAction == .select(best, isAll: false))
        await store.send(.selectAllButtonTapped) {
            $0.selection = Set(best + ["slowmo"])
        }
        #expect(store.state.isSelectionFull)
        #expect(store.state.selectAllAction == .deselect)

        let extra = videos[limit - 1].id
        await store.send(.itemTapped(id: extra)) {
            $0.isLimitHintVisible = true
            $0.limitHitCount = 1
        }
        await clock.advance(by: .seconds(2))
        await store.send(.itemTapped(id: extra)) {
            $0.limitHitCount = 2
        }
        await clock.advance(by: .seconds(2))
        await clock.advance(by: .seconds(1))
        await store.receive(\.limitHintExpired) {
            $0.isLimitHintVisible = false
        }

        // Сняли один — можно выбрать другой.
        await store.send(.itemTapped(id: "slowmo")) {
            $0.selection = Set(best)
        }
        await store.send(.itemTapped(id: extra)) {
            $0.selection = Set(best + [extra])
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
        await store.send(.itemTapped(id: "small")) {
            $0.selection = ["small"]
        }
        await store.send(.itemTapped(id: "big")) {
            $0.selection = ["small", "big"]
        }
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

    /// Файл пропал из галереи — он уходит и из выбора.
    @Test func deletedFileLeavesSelection() async {
        let store = await loadedStore()
        await store.send(.itemTapped(id: "big")) {
            $0.selection = ["big"]
        }
        await store.send(.itemTapped(id: "small")) {
            $0.selection = ["big", "small"]
        }
        let library = Self.library.filter { $0.id != "big" }
        await store.send(.scanUpdated(library)) {
            $0.items = library
        }
        await store.receive(\.entriesComputed) {
            $0.entries = IdentifiedArray(
                uniqueElements: MediaBrowserFeature.sorted(
                    MediaBrowserFeature.entries(from: library, category: .videos, settings: UserSettings()),
                    by: .savings))
            $0.selection = ["small"]
        }
    }

    /// Пользователь отключил «Видео с киноэффектом» в настройках — файл становится рекомендуемым,
    /// а выбор остаётся прежним.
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
        }
        await store.send(.itemTapped(id: "small")) {
            $0.selection = ["small"]
        }

        store.state.$settings.withLock { $0.exclusions.set(.cinematic, active: false) }
        var settings = UserSettings()
        settings.exclusions.set(.cinematic, active: false)
        await store.receive(\.settingsChanged)
        await store.receive(\.entriesComputed) {
            $0.entries = IdentifiedArray(uniqueElements: Self.expectedEntries(settings: settings))
        }
        #expect(store.state.selectAllAction == .select(["big", "cine"], isAll: true))
        await task.cancel()
    }

    /// Колонки сохраняются в настройках пользователя и ничего не пересчитывают: подписка на настройки
    /// отзывается только на следующую смену исключений.
    @Test func columnsAreSavedWithoutRecomputingEntries() async {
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
        }
        #expect(store.state.columns == .three)

        await store.send(.columnsChanged(.five)) {
            $0.$settings.withLock { $0.browserColumns = .five }
        }
        #expect(store.state.columns == .five)

        store.state.$settings.withLock { $0.exclusions.set(.cinematic, active: false) }
        var settings = UserSettings(browserColumns: .five)
        settings.exclusions.set(.cinematic, active: false)
        await store.receive(\.settingsChanged, settings)
        await store.receive(\.entriesComputed) {
            $0.entries = IdentifiedArray(uniqueElements: Self.expectedEntries(settings: settings))
        }
        await task.cancel()
    }
}
