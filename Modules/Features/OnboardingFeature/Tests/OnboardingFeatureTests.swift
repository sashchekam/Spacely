import ComposableArchitecture
import SpacelyCore
import Testing

@testable import OnboardingFeature

@MainActor
struct OnboardingFeatureTests {
    @Test(arguments: [LibraryAccess.full, .limited, .denied])
    func continueRequestsAccessAndFinishes(access: LibraryAccess) async {
        let store = TestStore(initialState: OnboardingFeature.State()) {
            OnboardingFeature()
        } withDependencies: {
            $0.photoLibrary.requestAuthorization = { access }
        }
        await store.send(.continueButtonTapped)
        await store.receive(\.authorizationResponse, access)
        await store.receive(\.delegate.finished, access)
    }
}
