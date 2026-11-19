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

@MainActor
struct RemoteConfigDebugTests {
    /// The state reads the snapshot through the client it's created with, so it's created with the test's client.
    private func makeKeyStore(
        _ name: String, client: RemoteConfigClient
    ) -> TestStoreOf<RemoteConfigKeyFeature> {
        let state = withDependencies {
            $0.remoteConfig = client
        } operation: {
            RemoteConfigKeyFeature.State(name: name)
        }
        let store = TestStore(initialState: state) {
            RemoteConfigKeyFeature()
        } withDependencies: {
            $0.remoteConfig = client
        }
        // The shared snapshot follows the client on its own; the tests check the client.
        store.exhaustivity = .off(showSkippedAssertions: false)
        return store
    }

    @Test func routeOpensParameterOverList() {
        let state = DebugMenuFeature.State(screen: .remoteConfigKey("demo_limit"))
        #expect(state.path.count == 2)
        #expect(state.path.last?.remoteConfigKey?.name == "demo_limit")
    }

    @Test func draftStartsWithCurrentValue() {
        var snapshot = RemoteConfigSnapshot(remote: ["demo_banner": #"{"title":"Hi"}"#])
        snapshot.override(\.demoLimit, 3)
        let client = RemoteConfigClient.inMemory(snapshot)
        #expect(makeKeyStore("demo_limit", client: client).state.draft == "3")
        #expect(makeKeyStore("demo_title", client: client).state.draft == "Spacely")
        #expect(
            makeKeyStore("demo_banner", client: client).state.draft == """
                {
                  "priority" : 0,
                  "title" : "Hi"
                }
                """)
    }

    @Test func applySavesNormalizedOverride() async {
        let client = RemoteConfigClient.inMemory()
        let store = makeKeyStore("demo_limit", client: client)
        await store.send(\.binding.draft, " 42 ")
        await store.send(.applyButtonTapped)
        await store.finish()
        #expect(client.snapshot().overrides == ["demo_limit": "42"])
    }

    @Test func invalidDraftShowsErrorUntilEdited() async {
        let client = RemoteConfigClient.inMemory()
        let store = makeKeyStore("demo_banner", client: client)
        await store.send(\.binding.draft, #"{"priority": "high"}"#)
        await store.send(.applyButtonTapped) {
            $0.draftError = RemoteConfigValueError(
                kind: .json, details: "priority: Expected to decode Int but found a string instead.")
        }
        #expect(client.snapshot().overrides.isEmpty)
        await store.send(\.binding.draft, #"{"priority": 2}"#) {
            $0.draftError = nil
        }
    }

    @Test func boolOverrideAndRemoval() async {
        let client = RemoteConfigClient.inMemory()
        let store = makeKeyStore("demo_enabled", client: client)
        await store.send(.boolOverrideSelected(true))
        await store.finish()
        #expect(client.snapshot().overrides == ["demo_enabled": "true"])
        await store.send(.boolOverrideSelected(nil))
        await store.finish()
        #expect(client.snapshot().overrides.isEmpty)
    }

    @Test func removingOverrideRestoresDraft() async {
        var snapshot = RemoteConfigSnapshot(remote: ["demo_title": "Remote"])
        snapshot.overrides["demo_title"] = "Local"
        let client = RemoteConfigClient.inMemory(snapshot)
        let store = makeKeyStore("demo_title", client: client)
        #expect(store.state.draft == "Local")
        await store.send(.removeOverrideButtonTapped) {
            $0.draft = "Remote"
        }
        await store.finish()
        #expect(client.snapshot().overrides.isEmpty)
    }

    @Test func refreshAndReset() async {
        let refreshed = LockIsolated<[Bool]>([])
        let isReset = LockIsolated(false)
        let store = TestStore(initialState: DebugMenuFeature.State()) {
            DebugMenuFeature()
        } withDependencies: {
            $0.remoteConfig.refresh = { force in refreshed.withValue { $0.append(force) } }
            $0.remoteConfig.removeAllOverrides = { isReset.setValue(true) }
        }
        await store.send(.refreshRemoteConfigButtonTapped) {
            $0.isRefreshingRemoteConfig = true
        }
        await store.receive(\.remoteConfigRefreshed) {
            $0.isRefreshingRemoteConfig = false
        }
        #expect(refreshed.value == [true])
        await store.send(.removeAllOverridesButtonTapped)
        #expect(isReset.value)
    }
}

@MainActor
struct AnalyticsDebugTests {
    @Test func routeOpensJournal() {
        let state = DebugMenuFeature.State(screen: .analytics)
        #expect(state.path.count == 1)
        #expect(state.path.last?.analytics != nil)
    }

    /// The test event numbers itself after the journal, so successive taps differ in DebugView.
    @Test func testEventIsNumberedAfterJournal() async {
        var status = AnalyticsStatus()
        status.record(.debugTest(number: 1), at: Date())
        let client = AnalyticsClient.inMemory(status)
        let state = withDependencies {
            $0.analytics = client
        } operation: {
            DebugMenuFeature.State()
        }
        let store = TestStore(initialState: state) {
            DebugMenuFeature()
        } withDependencies: {
            $0.analytics = client
        }
        // The shared status follows the client on its own; the test checks the client.
        store.exhaustivity = .off(showSkippedAssertions: false)

        await store.send(.sendTestEventButtonTapped)
        await store.finish()
        #expect(client.status().journal.map(\.event) == [.debugTest(number: 2), .debugTest(number: 1)])
        // Mocks have no Firebase.
        #expect(client.status().journal.allSatisfy { !$0.isSent })
    }

    @Test func journalFiltersByName() {
        var status = AnalyticsStatus()
        status.record(.debugTest(number: 1), at: Date())
        let state = withDependencies {
            $0.analytics = .inMemory(status)
        } operation: {
            AnalyticsJournalFeature.State()
        }
        #expect(state.entries.count == 1)
        var filtered = state
        filtered.query = "nothing"
        #expect(filtered.entries.isEmpty)
    }
}
