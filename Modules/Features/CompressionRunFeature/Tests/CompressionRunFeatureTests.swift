import ComposableArchitecture
import Testing

@testable import CompressionRunFeature

@MainActor
struct CompressionRunFeatureTests {
    @Test func doneDismisses() async {
        let dismissed = LockIsolated(false)
        let store = TestStore(initialState: CompressionRunFeature.State()) {
            CompressionRunFeature()
        } withDependencies: {
            $0.dismiss = DismissEffect { dismissed.setValue(true) }
        }
        await store.send(.doneButtonTapped)
        #expect(dismissed.value)
    }
}
