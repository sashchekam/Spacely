import ComposableArchitecture
import Testing

@testable import OnboardingFeature

@MainActor
struct OnboardingFeatureTests {
    @Test func continueFinishesOnboarding() async {
        let store = TestStore(initialState: OnboardingFeature.State()) { OnboardingFeature() }
        await store.send(.continueButtonTapped)
        await store.receive(\.delegate.finished)
    }
}
