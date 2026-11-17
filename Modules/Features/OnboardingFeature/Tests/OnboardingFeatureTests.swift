import ComposableArchitecture
import SpacelyCore
import Testing

@testable import OnboardingFeature

@MainActor
struct OnboardingFeatureTests {
    @Test(arguments: [LibraryAccess.full, .limited, .denied])
    func continueRequestsAccessAndFinishes(access: LibraryAccess) async {
        let store = TestStore(initialState: OnboardingFeature.State(page: .access)) {
            OnboardingFeature()
        } withDependencies: {
            $0.photoLibrary.requestAuthorization = { access }
        }
        await store.send(.continueButtonTapped) {
            $0.isRequestingAccess = true
        }
        await store.receive(\.authorizationResponse, access) {
            $0.isRequestingAccess = false
        }
        await store.receive(\.delegate.finished, access)
    }

    @Test func nextGoesThroughPagesToAccessRequest() async {
        let store = TestStore(initialState: OnboardingFeature.State()) {
            OnboardingFeature()
        } withDependencies: {
            $0.photoLibrary.requestAuthorization = { .full }
        }
        await store.send(.nextButtonTapped) {
            $0.page = .privacy
        }
        await store.send(.nextButtonTapped) {
            $0.page = .access
        }
        // На последней странице «Продолжить» запрашивает доступ.
        await store.send(.nextButtonTapped)
        await store.receive(\.continueButtonTapped) {
            $0.isRequestingAccess = true
        }
        await store.receive(\.authorizationResponse, .full) {
            $0.isRequestingAccess = false
        }
        await store.receive(\.delegate.finished, .full)
    }
}
