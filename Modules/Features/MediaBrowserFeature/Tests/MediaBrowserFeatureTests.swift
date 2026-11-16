import ComposableArchitecture
import Testing

@testable import MediaBrowserFeature

@MainActor
struct MediaBrowserFeatureTests {
    @Test func compressButtonRequestsCompressionOfCategory() async {
        let store = TestStore(initialState: MediaBrowserFeature.State(category: .raw)) { MediaBrowserFeature() }
        await store.send(.compressButtonTapped)
        await store.receive(\.delegate.compress, .raw)
    }

    @Test func itemTapOpensComparison() async {
        let store = TestStore(initialState: MediaBrowserFeature.State(category: .videos)) { MediaBrowserFeature() }
        await store.send(.itemTapped(id: "A"))
        await store.receive(\.delegate.compare, "A")
    }
}
