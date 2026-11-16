import ComposableArchitecture
import SpacelyCore
import TestSupport
import Testing

@testable import OverviewFeature

@MainActor
struct OverviewFeatureTests {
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

    @Test func scanUpdatesSummary() async {
        let items: [MediaItem] = [.sampleVideo(id: "v1"), .sampleScreenshot(id: "s1")]
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.photoLibrary.authorizationStatus = { .limited }
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .scanning(processed: 1, total: 2), items: [items[0]]))
                    continuation.yield(LibraryScan(phase: .upToDate, items: items))
                    continuation.finish()
                }
            }
        }

        await store.send(.task) {
            $0.access = .limited
        }
        await store.receive(\.scanUpdated) {
            $0.scanPhase = .scanning(processed: 1, total: 2)
            $0.summary = LibrarySummary(items: [items[0]])
        }
        await store.receive(\.scanUpdated) {
            $0.scanPhase = .upToDate
            $0.summary = LibrarySummary(items: items)
        }
    }

    @Test(arguments: [LibraryAccess.notDetermined, .denied, .restricted])
    func withoutAccessScannerIsNotStarted(access: LibraryAccess) async {
        // libraryScanner не подменён: обращение к нему провалит тест.
        let store = TestStore(initialState: OverviewFeature.State()) {
            OverviewFeature()
        } withDependencies: {
            $0.photoLibrary.authorizationStatus = { access }
        }
        await store.send(.task) {
            $0.access = access
        }
    }
}
