import ComposableArchitecture
import Foundation
import SpacelyCore
import Testing

@testable import DebugMenuFeature

@MainActor
struct DebugMenuFeatureTests {
    @Test func showsCurrentBuild() {
        let build = BuildInfo(version: "2.0", build: "100", bundleID: "app.spacely.Spacely", commit: "abc1234")
        let state = withDependencies {
            $0.buildInfo.current = { build }
        } operation: {
            DebugMenuFeature.State()
        }
        #expect(state.build == build)
    }

    @Test func closeDismisses() async {
        let isDismissed = LockIsolated(false)
        let store = TestStore(initialState: DebugMenuFeature.State()) {
            DebugMenuFeature()
        } withDependencies: {
            $0.dismiss = DismissEffect { isDismissed.setValue(true) }
        }
        await store.send(.closeButtonTapped)
        #expect(isDismissed.value)
    }
}
