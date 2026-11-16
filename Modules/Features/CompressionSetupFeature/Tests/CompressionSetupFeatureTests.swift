import ComposableArchitecture
import Testing

@testable import CompressionSetupFeature

@MainActor
struct CompressionSetupFeatureTests {
    @Test func startButtonStartsCompression() async {
        let store = TestStore(initialState: CompressionSetupFeature.State(category: .videos)) {
            CompressionSetupFeature()
        }
        await store.send(.startButtonTapped)
        await store.receive(\.delegate.start)
    }

    @Test func cancelDismisses() async {
        let dismissed = LockIsolated(false)
        let store = TestStore(initialState: CompressionSetupFeature.State()) {
            CompressionSetupFeature()
        } withDependencies: {
            $0.dismiss = DismissEffect { dismissed.setValue(true) }
        }
        await store.send(.cancelButtonTapped)
        #expect(dismissed.value)
    }
}
