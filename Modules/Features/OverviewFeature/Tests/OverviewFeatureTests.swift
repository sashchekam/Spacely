import ComposableArchitecture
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
}
