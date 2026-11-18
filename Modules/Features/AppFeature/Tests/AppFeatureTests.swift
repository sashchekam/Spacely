import ComposableArchitecture
import CompressionSetupFeature
import Foundation
import MediaBrowserFeature
import SpacelyCore
import TestSupport
import Testing

@testable import AppFeature

@MainActor
struct AppFeatureTests {
    @Test func categoryFromOverviewOpensBrowser() async {
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() }

        await store.send(\.overview.categoryTapped, .videos)
        await store.receive(\.overview.delegate.openCategory, .videos) {
            $0.path[id: 0] = .mediaBrowser(.init(category: .videos))
            $0.overview.selection = .category(.videos)
        }
    }

    @Test func compareReplacesDetailColumn() async {
        let store = TestStore(initialState: AppFeature.State(route: .comparison(.videos, itemID: "A"))) {
            AppFeature()
        }

        await store.send(\.path[id: 0].mediaBrowser.compareMenuTapped, "B")
        await store.receive(\.path[id: 0].mediaBrowser.delegate.compare, "B") {
            $0.path.pop(from: 1)
            $0.path[id: 2] = .comparison(.init(itemID: "B"))
        }
    }

    @Test func startingCompressionReplacesSetupWithProgress() async {
        let store = TestStore(initialState: AppFeature.State(route: .compressionSetup(.videos))) { AppFeature() }

        await store.send(\.destination.compressionSetup.delegate.started) {
            $0.destination = .compressionRun(.init())
        }
    }

    @Test func compressionRowOnOverviewOpensProgress() async {
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() }

        await store.send(\.overview.compressionRowTapped)
        await store.receive(\.overview.delegate.openCompressionRun) {
            $0.destination = .compressionRun(.init())
        }
    }

    @Test func finishedOnboardingStartsScanner() async {
        let store = TestStore(initialState: AppFeature.State(route: .onboarding)) {
            AppFeature()
        } withDependencies: {
            $0.photoLibrary.requestAuthorization = { .full }
            $0.photoLibrary.authorizationStatus = { .full }
            $0.deviceStorage.current = { DeviceStorage(totalCapacity: 10, availableCapacity: 5) }
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .upToDate, items: []))
                    continuation.finish()
                }
            }
            $0.compressionQueue.updates = { AsyncStream { $0.finish() } }
            $0.widgetSnapshot.update = { _ in }
        }
        store.exhaustivity = .off

        await store.send(\.destination.onboarding.continueButtonTapped)
        await store.receive(\.destination.onboarding.delegate.finished, .full) {
            $0.destination = nil
        }
        await store.receive(\.overview.sceneBecameActive) {
            $0.overview.access = .full
        }
        await store.receive(\.overview.summaryComputed) {
            $0.overview.scanPhase = .upToDate
            $0.overview.summary = .empty
        }
        await store.skipInFlightEffects()
    }

    @Test func undeterminedAccessShowsOnboarding() async {
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
        await store.send(\.overview.delegate.accessRequired) {
            $0.destination = .onboarding(.init())
        }
        // Поверх уже открытого экрана онбординг не показывается.
        let busy = TestStore(initialState: AppFeature.State(route: .compressionRun)) { AppFeature() }
        await busy.send(\.overview.delegate.accessRequired)
    }

    // MARK: - Сплэш

    /// Обзор проверил доступ — сплэш уходит в карточку «Можно освободить», после анимации исчезает.
    @Test func splashRevealsOverviewOnceAccessIsKnown() async {
        let store = TestStore(initialState: AppFeature.State(splash: .waiting)) {
            AppFeature()
        } withDependencies: {
            $0.launch(access: .full)
        }
        store.exhaustivity = .off

        await store.send(\.overview.task) {
            $0.overview.access = .full
            $0.splash = .revealing(.overview)
        }
        await store.send(.splashFinished) {
            $0.splash = nil
        }
        await store.skipInFlightEffects()
    }

    /// Первый запуск: пока обзор не попросил онбординг, сплэш ждёт, затем уходит в онбординг.
    @Test func splashRevealsOnboardingOnFirstLaunch() async {
        let store = TestStore(initialState: AppFeature.State(splash: .waiting)) {
            AppFeature()
        } withDependencies: {
            $0.launch(access: .notDetermined)
        }
        store.exhaustivity = .off

        await store.send(\.overview.task) {
            $0.overview.access = .notDetermined
        }
        #expect(store.state.splash == .waiting)
        await store.receive(\.overview.delegate.accessRequired) {
            $0.destination = .onboarding(.init())
            $0.splash = .revealing(.onboarding)
        }
        await store.skipInFlightEffects()
    }

    /// Ссылка при запуске открыла другой экран — сплэш растворяется, а не уходит в карточку обзора.
    @Test func splashDissolvesWhenLinkOpensAnotherScreen() async {
        let store = TestStore(initialState: AppFeature.State(splash: .waiting)) {
            AppFeature()
        } withDependencies: {
            $0.launch(access: .full)
        }
        store.exhaustivity = .off

        await store.send(.deepLink(.route(.settings)))
        #expect(store.state.splash == .waiting)
        await store.send(\.overview.task) {
            $0.splash = .revealing(.other)
        }
        await store.skipInFlightEffects()
    }

    /// «Выбрать вручную» с иконки: обзор с `PhotosPicker` вместо открытых экранов; ссылка на другой экран его закрывает.
    @Test func manualSelectionRouteOpensPicker() async {
        let store = TestStore(initialState: AppFeature.State(route: .compressionRun)) { AppFeature() }

        await store.send(.deepLink(.route(.manualSelection))) {
            $0.destination = nil
            $0.overview.isPickerPresented = true
        }
        await store.send(.deepLink(.route(.browser(.videos)))) {
            $0.overview.isPickerPresented = false
            $0.path[id: 0] = .mediaBrowser(.init(category: .videos))
            $0.overview.selection = .category(.videos)
        }
    }

    /// Без доступа к галерее выбирать не из чего — `PhotosPicker` не открывается.
    @Test func manualSelectionRouteWithoutAccessKeepsOverview() async {
        var state = AppFeature.State()
        state.overview.access = .denied
        let store = TestStore(initialState: state) { AppFeature() }

        await store.send(.deepLink(.route(.manualSelection)))
    }

    /// Пока пользователя не спросили о доступе, ссылка (быстрое действие на иконке) не закрывает онбординг —
    /// экран открывается под ним, страница онбординга остаётся той же.
    @Test func linkKeepsOnboardingUntilAccessIsAnswered() async {
        var state = AppFeature.State()
        state.overview.access = .notDetermined
        state.destination = .onboarding(.init(page: .privacy))
        let store = TestStore(initialState: state) { AppFeature() }

        await store.send(.deepLink(.route(.manualSelection)))
        await store.send(.deepLink(.route(.browser(.videos)))) {
            $0.path[id: 0] = .mediaBrowser(.init(category: .videos))
            $0.overview.selection = .category(.videos)
        }
    }

    /// Запуск с маршрутом открывает экран сразу, без сплэша.
    @Test func launchRouteSkipsSplash() {
        #expect(AppFeature.State(route: .overview).splash == nil)
        #expect(AppFeature.State().splash == nil)
    }

    @Test func manualSelectionOpensSetupWithPickedFiles() async {
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
        await store.send(\.overview.delegate.compress, ["a", "b"]) {
            $0.destination = .compressionSetup(CompressionSetupFeature.State(assetIDs: ["a", "b"]))
        }
    }

    /// iPad: шторка в правой колонке следует за выбором в списке; сравнение заменяет шторку.
    @Test func setupFollowsBrowserSelection() async {
        let big = MediaItem.sampleVideo(id: "big", fileSize: 800_000_000)
        let small = MediaItem.sampleVideo(id: "small", fileSize: 200_000_000)
        var browser = MediaBrowserFeature.State(
            category: .videos,
            entries: [
                .init(item: big, estimate: SavingsEstimate(originalSize: 800, estimatedSize: 100)),
                .init(item: small, estimate: SavingsEstimate(originalSize: 200, estimatedSize: 50)),
            ],
            selection: ["big"])
        var state = AppFeature.State()
        state.path.append(.mediaBrowser(browser))
        let store = TestStore(initialState: state) { AppFeature() }

        await store.send(\.path[id: 0].mediaBrowser.compressButtonTapped) {
            $0.overview.selection = .category(.videos)
        }
        await store.receive(\.path[id: 0].mediaBrowser.delegate.compress) {
            $0.destination = .compressionSetup(CompressionSetupFeature.State(category: .videos, items: [big]))
        }
        await store.send(\.path[id: 0].mediaBrowser.itemTapped, "small") {
            $0.path[id: 0, case: \.mediaBrowser]?.selection = ["big", "small"]
            $0.destination = .compressionSetup(CompressionSetupFeature.State(category: .videos, items: [big, small]))
        }
        await store.send(\.path[id: 0].mediaBrowser.compareMenuTapped, "big")
        await store.receive(\.path[id: 0].mediaBrowser.delegate.compare, "big") {
            $0.destination = nil
            $0.path[id: 1] = .comparison(.init(itemID: "big"))
        }
    }

    /// iPad: другая категория в боковой панели закрывает шторку сжатия прежнего списка.
    @Test func openingAnotherCategoryClosesSetupPanel() async {
        let store = TestStore(initialState: AppFeature.State(route: .compressionSetup(.videos))) { AppFeature() }
        await store.send(\.overview.categoryTapped, .raw)
        await store.receive(\.overview.delegate.openCategory, .raw) {
            $0.destination = nil
            $0.path.pop(from: 0)
            $0.path[id: 1] = .mediaBrowser(.init(category: .raw))
            $0.overview.selection = .category(.raw)
        }
    }

    @Test func deepLinkReplacesWholeNavigationState() async {
        let store = TestStore(initialState: AppFeature.State(route: .compressionSetup(.videos))) { AppFeature() }

        await store.send(.openURL(URL(string: "spacely://settings")!))
        await store.receive(\.deepLink) {
            $0.destination = nil
            $0.path.pop(from: 0)
            $0.path[id: 1] = .settings(.init())
            $0.overview.selection = .settings
        }
    }

    @Test func unknownLinkIsIgnored() async {
        let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
        await store.send(.openURL(URL(string: "spacely://nope")!))
    }

    @Test func columnsFollowPath() {
        let state = AppFeature.State(route: .comparison(.raw, itemID: "A"))
        #expect(state.contentColumnID == state.path.ids.first)
        #expect(state.detailColumnID == state.path.ids.last)
        #expect(AppFeature.State(route: .browser(.raw)).detailColumnID == nil)
        #expect(AppFeature.State(route: .overview).contentColumnID == nil)
    }
}

extension DependencyValues {
    /// Обзор при запуске: доступ к галерее, объём хранилища, пустые сканер и очередь, виджет без последствий.
    fileprivate mutating func launch(access: LibraryAccess) {
        photoLibrary.authorizationStatus = { access }
        deviceStorage.current = { DeviceStorage(totalCapacity: 10, availableCapacity: 5) }
        libraryScanner.updates = { AsyncStream { $0.finish() } }
        compressionQueue.updates = { AsyncStream { $0.finish() } }
        widgetSnapshot.update = { _ in }
    }
}
