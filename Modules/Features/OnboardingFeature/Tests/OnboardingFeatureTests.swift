import ComposableArchitecture
import SpacelyCore
import TestSupport
import Testing

@testable import OnboardingFeature

@MainActor
struct OnboardingFeatureTests {
    @Test(arguments: [LibraryAccess.full, .limited, .denied])
    func continueRequestsAccessAndFinishes(access: LibraryAccess) async {
        let recorder = AnalyticsRecorder()
        let store = TestStore(initialState: OnboardingFeature.State(page: .access)) {
            OnboardingFeature()
        } withDependencies: {
            $0.analytics = recorder.client
            $0.photoLibrary.requestAuthorization = { access }
        }
        await store.send(.continueButtonTapped) {
            $0.isRequestingAccess = true
        }
        await store.receive(\.authorizationResponse, access) {
            $0.isRequestingAccess = false
        }
        await store.receive(\.delegate.finished, access)
        #expect(recorder.events == [.libraryAccessResolved(access), .tutorialComplete])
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
        // On the last page "Continue" requests access.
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
