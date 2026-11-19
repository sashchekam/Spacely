import ComposableArchitecture
import CompressionSetupFeature
import DebugMenuFeature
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
        // Onboarding isn't shown over an already open screen.
        let busy = TestStore(initialState: AppFeature.State(route: .compressionRun)) { AppFeature() }
        await busy.send(\.overview.delegate.accessRequired)
    }

    // MARK: - Splash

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

    @Test func manualSelectionRouteWithoutAccessKeepsOverview() async {
        var state = AppFeature.State()
        state.overview.access = .denied
        let store = TestStore(initialState: state) { AppFeature() }

        await store.send(.deepLink(.route(.manualSelection)))
    }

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
            $0.navigationSource = .deepLink
            $0.destination = nil
            $0.path.pop(from: 0)
            $0.path[id: 1] = .settings(.init())
            $0.overview.selection = .settings
        }
    }

    @Test func shakeOpensDebugMenuOverOpenScreen() async {
        let store = TestStore(initialState: AppFeature.State(route: .compressionRun)) { AppFeature() }

        await store.send(.deviceShaken) {
            $0.debugMenu = DebugMenuFeature.State()
        }
        // Shaking again keeps the open menu.
        await store.send(.deviceShaken)
        await store.send(\.debugMenu.closeButtonTapped)
        await store.receive(\.debugMenu.dismiss) {
            $0.debugMenu = nil
        }
        #expect(store.state.destination == .compressionRun(.init()))
    }

    @Test func linkClosesDebugMenu() async {
        let store = TestStore(initialState: AppFeature.State(route: .debugMenu(nil))) { AppFeature() }
        #expect(store.state.debugMenu != nil)

        await store.send(.deepLink(.route(.compressionRun))) {
            $0.debugMenu = nil
            $0.destination = .compressionRun(.init())
        }
    }

    /// The choice from settings applies at launch and on every change; the first `setConsent` is what lets analytics
    /// send at all.
    @Test func analyticsFollowsConsentFromSettings() async {
        let recorder = AnalyticsRecorder()
        await withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            @Shared(.userSettings)
            var settings
            let store = TestStore(initialState: AppFeature.State()) {
                AppFeature()
            } withDependencies: {
                $0.analytics = recorder.client
                $0.remoteConfig.refresh = { _ in }
            }

            await store.send(.task)
            await store.receive(\.analyticsConsentChanged, true) {
                $0.analyticsInitialized = true
                $0.lastVisit = .init(screen: .overview)
            }

            $settings.withLock { $0.sharesAnalytics = false }
            await store.receive(\.analyticsConsentChanged, false)
            // Other settings don't touch consent.
            $settings.withLock { $0.preset = .maximum }
            // The settings subscription lives as long as the app.
            store.exhaustivity = .off
            await store.skipInFlightEffects()
            #expect(recorder.consent == [true, false])
        }
    }

    @Test func widgetScreenIsLoggedOnceAndDismissalReturnsToBrowser() async {
        let recorder = AnalyticsRecorder()
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.analytics = recorder.client
        }
        store.exhaustivity = .off
        await store.send(.analyticsConsentChanged(true))
        await store.send(.openURL(AppLink.category(.videos)))
        await store.receive(\.deepLink)
        await store.send(.deepLink(.route(.browser(.videos))))
        await store.send(.deepLink(.route(.compressionSetup(.videos))))
        await store.send(.destination(.dismiss))
        await store.finish()
        #expect(
            recorder.events == [
                .screenView(.overview, category: nil, source: .inApp),
                .screenView(.browser, category: .videos, source: .widget),
                .screenView(.compressionSetup, category: .videos, source: .inApp),
                .screenView(.browser, category: .videos, source: .inApp),
            ])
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
    fileprivate mutating func launch(access: LibraryAccess) {
        photoLibrary.authorizationStatus = { access }
        deviceStorage.current = { DeviceStorage(totalCapacity: 10, availableCapacity: 5) }
        libraryScanner.updates = { AsyncStream { $0.finish() } }
        compressionQueue.updates = { AsyncStream { $0.finish() } }
        widgetSnapshot.update = { _ in }
    }
}
