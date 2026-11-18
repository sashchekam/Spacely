import ComposableArchitecture
import Foundation
import SpacelyCore
import TestSupport
import Testing

@testable import OverviewFeature

@MainActor
struct OverviewFeatureTests {
    nonisolated static let storage = DeviceStorage(totalCapacity: 128_000_000_000, availableCapacity: 16_000_000_000)

    /// Состояние со своим хранилищем настроек: изменения не попадают в параллельные тесты.
    func isolatedState() -> OverviewFeature.State {
        withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            OverviewFeature.State()
        }
    }

    @Test func categoryTapOpensCategory() async {
        let store = TestStore(initialState: OverviewFeature.State()) { OverviewFeature() }
        await store.send(.categoryTapped(.videos))
        await store.receive(\.delegate.openCategory, .videos)
    }

    @Test func settingsButtonOpensSettings() async {
        let store = TestStore(initialState: OverviewFeature.State()) { OverviewFeature() }
        await store.send(.settingsButtonTapped)
        await store.receive(\.delegate.openSettings)
    }

    @Test func scanUpdatesSummaryAndStorage() async {
        let items: [MediaItem] = [.sampleVideo(id: "v1"), .sampleScreenshot(id: "s1")]
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.widgetSnapshot.update = { _ in }
            $0.photoLibrary.authorizationStatus = { .limited }
            $0.deviceStorage.current = { Self.storage }
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .scanning(processed: 1, total: 2), items: [items[0]]))
                    continuation.yield(LibraryScan(phase: .upToDate, items: items))
                    continuation.finish()
                }
            }
            $0.compressionQueue.updates = { AsyncStream { $0.finish() } }
        }
        store.exhaustivity = .off

        let task = await store.send(.task) {
            $0.access = .limited
        }
        await store.receive(\.storageLoaded) {
            $0.storage = Self.storage
        }
        await store.receive(\.summaryComputed) {
            $0.scanPhase = .upToDate
            $0.summary = LibrarySummary(items: items)
        }
        await task.cancel()
    }

    /// Первое сканирование: «Анализируем галерею» до конца, суммы по неполным данным не считаются —
    /// «Можно освободить» и категории появляются один раз, а не растут с каждой пачкой.
    @Test func firstScanShowsAnalysisUntilScanFinishes() async {
        let items: [MediaItem] = [.sampleVideo(id: "v1"), .sampleScreenshot(id: "s1")]
        var state = isolatedState()
        state.access = .full
        let store = TestStore(initialState: state) {
            OverviewFeature()
        } withDependencies: {
            $0.widgetSnapshot.update = { _ in }
        }
        #expect(store.state.isAnalyzingLibrary)

        await store.send(.scanUpdated(LibraryScan(phase: .scanning(processed: 0, total: 2), items: []))) {
            $0.scanPhase = .scanning(processed: 0, total: 2)
        }
        await store.send(.scanUpdated(LibraryScan(phase: .scanning(processed: 1, total: 2), items: [items[0]]))) {
            $0.scanPhase = .scanning(processed: 1, total: 2)
            $0.items = [items[0]]
        }
        // Настройки сменили посреди анализа — считать всё ещё нечего.
        await store.send(.settingsChanged(UserSettings(preset: .maximum)))
        #expect(store.state.isAnalyzingLibrary)

        await store.send(.scanUpdated(LibraryScan(phase: .upToDate, items: items))) {
            $0.scanPhase = .upToDate
            $0.items = items
        }
        await store.receive(\.summaryComputed) {
            $0.summary = LibrarySummary(items: items)
        }
        #expect(!store.state.isAnalyzingLibrary)
    }

    /// Кэш сброшен (доступ сменился) и сканер начал с нуля: суммы старого набора файлов уходят, снова анализ.
    @Test func scanFromEmptyCacheShowsAnalysisAgain() async {
        let items: [MediaItem] = [.sampleVideo(id: "v1")]
        let store = TestStore(
            initialState: OverviewFeature.State(
                access: .full, scanPhase: .upToDate, summary: LibrarySummary(items: items))
        ) {
            OverviewFeature()
        }
        await store.send(.scanUpdated(LibraryScan(phase: .scanning(processed: 0, total: 3), items: []))) {
            $0.scanPhase = .scanning(processed: 0, total: 3)
            $0.summary = nil
        }
        #expect(store.state.isAnalyzingLibrary)
    }

    /// Устаревший токен: сканер проходит галерею с нуля, но кэш на экране — суммы остаются и пересчитываются.
    @Test func scanOverCachedDataKeepsSummary() async {
        let cached: [MediaItem] = [.sampleVideo(id: "v1")]
        let items = cached + [.sampleScreenshot(id: "s1")]
        let store = TestStore(
            initialState: OverviewFeature.State(
                access: .full, scanPhase: .updating, summary: LibrarySummary(items: cached))
        ) {
            OverviewFeature()
        } withDependencies: {
            $0.widgetSnapshot.update = { _ in }
        }
        await store.send(.scanUpdated(LibraryScan(phase: .scanning(processed: 1, total: 2), items: items))) {
            $0.scanPhase = .scanning(processed: 1, total: 2)
            $0.items = items
        }
        await store.receive(\.summaryComputed) {
            $0.summary = LibrarySummary(items: items)
        }
        #expect(!store.state.isAnalyzingLibrary)
    }

    /// Смена пресета в настройках пересчитывает «Можно освободить» без нового сканирования.
    @Test func settingsChangeRecomputesSummary() async {
        let items: [MediaItem] = [.sampleVideo(id: "v1"), .sampleProRAW(id: "r1")]
        let store = TestStore(initialState: isolatedState()) {
            OverviewFeature()
        } withDependencies: {
            $0.widgetSnapshot.update = { _ in }
            $0.photoLibrary.authorizationStatus = { .full }
            $0.deviceStorage.current = { Self.storage }
            $0.libraryScanner.updates = {
                AsyncStream { $0.yield(LibraryScan(phase: .upToDate, items: items)) }
            }
            $0.compressionQueue.updates = { AsyncStream { _ in } }
        }
        store.exhaustivity = .off

        let task = await store.send(.task)
        await store.receive(\.summaryComputed) {
            $0.summary = LibrarySummary(items: items)
        }

        store.state.$settings.withLock { $0.preset = .maximum }
        await store.receive(\.settingsChanged)
        await store.receive(\.summaryComputed) {
            $0.summary = LibrarySummary(items: items, settings: UserSettings(preset: .maximum))
        }
        #expect(
            store.state.summary!.selected.savedBytes > LibrarySummary(items: items).selected.savedBytes)
        await task.cancel()
    }

    @Test func interruptedCompressionShowsBannerAndResumes() async {
        let jobs = [CompressionJob.Status.completed, .pending].map {
            CompressionJob(id: UUID(), assetID: UUID().uuidString, kind: .photo, status: $0, originalSize: 1)
        }
        let batch = CompressionBatch(
            id: UUID(), createdAt: .now, settings: CompressionSettings(), saveMode: .replace, jobs: jobs)
        let resumed = LockIsolated(false)
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.photoLibrary.authorizationStatus = { .full }
            $0.deviceStorage.current = { Self.storage }
            $0.libraryScanner.updates = { AsyncStream { $0.finish() } }
            $0.compressionQueue.updates = {
                AsyncStream { continuation in
                    continuation.yield(.idle)
                    continuation.yield(CompressionQueueState(status: .paused(.interrupted), batch: batch))
                    // Прогресс внутри файла меньше процента не меняет сводку — лишних действий нет.
                    continuation.yield(
                        CompressionQueueState(
                            status: .paused(.interrupted), batch: batch, activeJobs: [jobs[1].id: .compressing(0.001)]))
                    continuation.finish()
                }
            }
            $0.compressionQueue.resume = { resumed.setValue(true) }
        }
        store.exhaustivity = .off

        let task = await store.send(.task)
        await store.receive(\.queueUpdated, nil)
        await store.receive(\.queueUpdated) {
            $0.queue = OverviewFeature.QueueSummary(
                status: .paused(.interrupted), finishedCount: 1, totalCount: 2, fractionCompleted: 0.5)
        }
        await store.send(.resumeCompressionButtonTapped)
        await store.receive(\.delegate.openCompressionRun)
        #expect(resumed.value)
        await task.cancel()
    }

    @Test(arguments: [LibraryAccess.denied, .restricted])
    func withoutAccessScannerIsNotStarted(access: LibraryAccess) async {
        // libraryScanner не подменён: обращение к нему провалит тест.
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.widgetSnapshot.update = { _ in }
            $0.photoLibrary.authorizationStatus = { access }
            $0.deviceStorage.current = { Self.storage }
        }
        await store.send(.task) {
            $0.access = access
        }
        await store.receive(\.storageLoaded) {
            $0.storage = Self.storage
        }
    }

    /// «Выбрать вручную», открытое ссылкой при запуске (быстрое действие на иконке), без доступа закрывается.
    @Test func pickerOpenedByLinkClosesWithoutAccess() async {
        var state = OverviewFeature.State()
        state.isPickerPresented = true
        let store = TestStore(initialState: state) {
            OverviewFeature()
        } withDependencies: {
            $0.widgetSnapshot.update = { _ in }
            $0.photoLibrary.authorizationStatus = { .denied }
            $0.deviceStorage.current = { Self.storage }
        }
        await store.send(.task) {
            $0.access = .denied
            $0.isPickerPresented = false
        }
        await store.receive(\.storageLoaded) {
            $0.storage = Self.storage
        }
    }

    /// Пользователя ещё не спрашивали о доступе — обзор просит показать онбординг.
    @Test func undeterminedAccessRequestsOnboarding() async {
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.widgetSnapshot.update = { _ in }
            $0.photoLibrary.authorizationStatus = { .notDetermined }
            $0.deviceStorage.current = { Self.storage }
        }
        store.exhaustivity = .off
        await store.send(.task) {
            $0.access = .notDetermined
        }
        await store.receive(\.delegate.accessRequired)
    }

    /// Доступ расширили в «Настройках» (ограниченный → полный): сканер собирает кэш заново.
    @Test func widenedAccessRescansLibrary() async {
        let rescanned = LockIsolated(false)
        var state = OverviewFeature.State(access: .limited)
        state.storage = Self.storage
        let store = TestStore(initialState: state) {
            OverviewFeature()
        } withDependencies: {
            $0.photoLibrary.authorizationStatus = { .full }
            $0.deviceStorage.current = { Self.storage }
            $0.libraryScanner.rescan = { rescanned.setValue(true) }
        }
        await store.send(.sceneBecameActive) {
            $0.access = .full
        }
        await store.receive(\.storageLoaded)
        #expect(rescanned.value)
    }

    @Test func manualSelectionRequestsCompression() async {
        let store = TestStore(initialState: OverviewFeature.State()) { OverviewFeature() }
        await store.send(.pickManuallyButtonTapped) {
            $0.isPickerPresented = true
        }
        await store.send(.manualSelectionPicked(["a", "b"])) {
            $0.isPickerPresented = false
        }
        await store.receive(\.delegate.compress, ["a", "b"])
    }

    /// Виджет видит то же, что обзор: итог по полным данным сканера и доступ к галерее.
    @Test func summaryIsSentToWidget() async {
        let items: [MediaItem] = [.sampleVideo(id: "v1"), .sampleScreenshot(id: "s1")]
        let sent = LockIsolated<[WidgetSnapshot]>([])
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.photoLibrary.authorizationStatus = { .limited }
            $0.deviceStorage.current = { Self.storage }
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .scanning(processed: 1, total: 2), items: [items[0]]))
                    continuation.yield(LibraryScan(phase: .upToDate, items: items))
                    continuation.finish()
                }
            }
            $0.compressionQueue.updates = { AsyncStream { $0.finish() } }
            $0.widgetSnapshot.update = { snapshot in sent.withValue { $0.append(snapshot) } }
        }
        store.exhaustivity = .off

        let task = await store.send(.task)
        await store.receive(\.summaryComputed)
        await task.cancel()
        await store.finish()

        // Пачка посреди сканирования с нуля в виджет не попадает — только итог.
        #expect(sent.value == [WidgetSnapshot(access: .limited, summary: LibrarySummary(items: items))])
    }

    /// Без доступа сумм не будет — виджет узнаёт об этом сразу и предлагает открыть приложение.
    @Test(arguments: [LibraryAccess.denied, .notDetermined])
    func accessWithoutReadingIsSentToWidget(access: LibraryAccess) async {
        let sent = LockIsolated<[WidgetSnapshot]>([])
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.photoLibrary.authorizationStatus = { access }
            $0.deviceStorage.current = { Self.storage }
            $0.widgetSnapshot.update = { snapshot in sent.withValue { $0.append(snapshot) } }
        }
        store.exhaustivity = .off

        await store.send(.task) {
            $0.access = access
        }
        await store.finish()
        #expect(sent.value == [WidgetSnapshot(access: access)])
    }

    /// Доступ отозвали в «Настройках», пока приложение было свёрнуто.
    @Test func revokedAccessIsSentToWidget() async {
        let sent = LockIsolated<[WidgetSnapshot]>([])
        let store = TestStore(initialState: OverviewFeature.State(access: .full)) {
            OverviewFeature()
        } withDependencies: {
            $0.photoLibrary.authorizationStatus = { .denied }
            $0.deviceStorage.current = { Self.storage }
            $0.widgetSnapshot.update = { snapshot in sent.withValue { $0.append(snapshot) } }
        }
        store.exhaustivity = .off

        await store.send(.sceneBecameActive) {
            $0.access = .denied
        }
        await store.finish()
        #expect(sent.value == [WidgetSnapshot(access: .denied)])
    }

    @Test func openSettingsOpensSystemSettings() async {
        let opened = LockIsolated<URL?>(nil)
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.openURL = OpenURLEffect {
                opened.setValue($0); return true
            }
        }
        await store.send(.openSystemSettingsButtonTapped)
        #expect(opened.value == OverviewFeature.systemSettingsURL)
    }
}
