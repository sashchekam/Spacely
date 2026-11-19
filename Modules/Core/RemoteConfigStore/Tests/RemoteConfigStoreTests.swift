import Dependencies
import Foundation
import SpacelyCore
import Testing

@testable import RemoteConfigStore

struct RemoteConfigStoreTests {
    private let directory = FileManager.default.temporaryDirectory
        .appending(component: "RemoteConfigStoreTests-\(UUID().uuidString)")
    private let fetchedAt = Date(timeIntervalSince1970: 1_795_000_000)

    private func store(
        fetcher: FakeFetcher? = nil, allowsOverrides: Bool = true, launchOverrides: [String: String] = [:]
    ) -> RemoteConfigStore {
        RemoteConfigStore(
            fetcher: fetcher, directory: directory, allowsOverrides: allowsOverrides, launchOverrides: launchOverrides)
    }

    @Test func withoutCacheStartsFromDefaults() {
        let store = store()
        #expect(store.snapshot == RemoteConfigSnapshot())
        #expect(store.snapshot[\.demoLimit] == 10)
    }

    @Test func withoutFetcherRefreshDoesNothing() async {
        let store = store()
        await store.refresh(force: true)
        #expect(store.snapshot == RemoteConfigSnapshot())
    }

    @Test func fetchedValuesApplyAndStartTheNextLaunch() async {
        let fetcher = FakeFetcher([.success(RemoteConfigFetch(values: ["demo_limit": "3"], fetchedAt: fetchedAt))])
        let store = store(fetcher: fetcher)
        #expect(store.snapshot.canFetch)
        await store.refresh(force: false)
        #expect(store.snapshot[\.demoLimit] == 3)
        #expect(store.snapshot.origin == .server(fetchedAt: fetchedAt))
        #expect(fetcher.forced == [false])

        let nextLaunch = self.store()
        #expect(nextLaunch.snapshot[\.demoLimit] == 3)
        #expect(nextLaunch.snapshot.origin == .cache(fetchedAt: fetchedAt))
    }

    @Test func failedFetchKeepsValues() async {
        let fetcher = FakeFetcher([
            .success(RemoteConfigFetch(values: ["demo_limit": "3"], fetchedAt: fetchedAt)),
            .failure(FakeFetcher.Failure()),
        ])
        let store = store(fetcher: fetcher)
        await store.refresh(force: false)
        await store.refresh(force: true)
        #expect(store.snapshot[\.demoLimit] == 3)
        #expect(store.snapshot.fetchError != nil)
        #expect(fetcher.forced == [false, true])
    }

    /// A refresh started while another is running waits for it instead of fetching again.
    @Test func concurrentRefreshesShareOneFetch() async {
        let fetcher = FakeFetcher(
            [.success(RemoteConfigFetch(values: [:], fetchedAt: fetchedAt))], delay: .milliseconds(100))
        let store = store(fetcher: fetcher)
        async let first: Void = store.refresh(force: false)
        async let second: Void = store.refresh(force: false)
        _ = await (first, second)
        #expect(fetcher.forced.count == 1)
    }

    @Test func overridesSurviveRelaunchWhereAllowed() {
        store().setOverride(name: "demo_limit", text: "7")
        #expect(store().snapshot[\.demoLimit] == 7)
        // An App Store build ignores saved overrides and doesn't take new ones.
        let release = store(allowsOverrides: false)
        #expect(release.snapshot[\.demoLimit] == 10)
        release.setOverride(name: "demo_limit", text: "5")
        #expect(release.snapshot.overrides.isEmpty)
    }

    @Test func launchOverridesWinButArentSaved() {
        store().setOverride(name: "demo_limit", text: "7")
        let launched = store(launchOverrides: ["demo_limit": "3", "demo_title": "Launch"])
        #expect(launched.snapshot[\.demoLimit] == 3)
        #expect(launched.snapshot[\.demoTitle] == "Launch")
        // An override set in the menu replaces the launch one.
        launched.setOverride(name: "demo_title", text: "Menu")
        #expect(launched.snapshot[\.demoTitle] == "Menu")

        let relaunched = store()
        #expect(relaunched.snapshot[\.demoLimit] == 7)
        #expect(relaunched.snapshot[\.demoTitle] == "Menu")
    }

    @Test func removeAllOverrides() {
        let store = store(launchOverrides: ["demo_enabled": "true"])
        store.setOverride(name: "demo_limit", text: "7")
        store.removeAllOverrides()
        #expect(store.snapshot.overrides.isEmpty)
        #expect(self.store().snapshot.overrides.isEmpty)
    }

    @Test func updatesStartWithCurrentSnapshotAndFollowChanges() async {
        let store = store()
        var updates = store.updates().makeAsyncIterator()
        #expect(await updates.next() == RemoteConfigSnapshot())
        store.setOverride(name: "demo_enabled", text: "true")
        #expect(await updates.next()?.overrides == ["demo_enabled": "true"])
    }
}

final class FakeFetcher: RemoteConfigFetcher {
    struct Failure: Error { }

    private let results: LockIsolated<[Result<RemoteConfigFetch, Failure>]>
    private let calls = LockIsolated<[Bool]>([])
    private let delay: Duration

    /// The results in order; the last one repeats.
    init(_ results: [Result<RemoteConfigFetch, Failure>], delay: Duration = .zero) {
        self.results = LockIsolated(results)
        self.delay = delay
    }

    /// `force` of every call.
    var forced: [Bool] { calls.value }

    func fetch(force: Bool) async throws -> RemoteConfigFetch {
        calls.withValue { $0.append(force) }
        if delay > .zero {
            try await Task.sleep(for: delay)
        }
        let result = results.withValue { results in
            results.count > 1 ? results.removeFirst() : results[0]
        }
        return try result.get()
    }
}
