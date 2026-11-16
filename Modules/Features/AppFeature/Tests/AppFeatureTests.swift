import ComposableArchitecture
import Foundation
import SpacelyCore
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

        await store.send(\.path[id: 0].mediaBrowser.itemTapped, "B")
        await store.receive(\.path[id: 0].mediaBrowser.delegate.compare, "B") {
            $0.path.pop(from: 1)
            $0.path[id: 2] = .comparison(.init(itemID: "B"))
        }
    }

    @Test func startingCompressionReplacesSetupWithProgress() async {
        let store = TestStore(initialState: AppFeature.State(route: .compressionSetup(.videos))) { AppFeature() }

        await store.send(\.destination.compressionSetup.startButtonTapped)
        await store.receive(\.destination.compressionSetup.delegate.start) {
            $0.destination = .compressionRun(.init())
        }
    }

    @Test func finishedOnboardingStartsScanner() async {
        let store = TestStore(initialState: AppFeature.State(route: .onboarding)) {
            AppFeature()
        } withDependencies: {
            $0.photoLibrary.requestAuthorization = { .full }
            $0.photoLibrary.authorizationStatus = { .full }
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .upToDate, items: []))
                    continuation.finish()
                }
            }
        }

        await store.send(\.destination.onboarding.continueButtonTapped)
        await store.receive(\.destination.onboarding.authorizationResponse, .full)
        await store.receive(\.destination.onboarding.delegate.finished, .full) {
            $0.destination = nil
        }
        await store.receive(\.overview.task) {
            $0.overview.access = .full
        }
        await store.receive(\.overview.scanUpdated) {
            $0.overview.scanPhase = .upToDate
            $0.overview.summary = .empty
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
