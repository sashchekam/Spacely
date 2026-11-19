import Dependencies
import DependenciesMacros
import Foundation

/// Remote config (Firebase): typed parameters from `RemoteConfigKeys` with local overrides from the debug menu.
///
/// Features usually read a parameter with `@SharedReader(.remoteConfig(\.demoLimit))`, which follows fetches and
/// overrides; the client is for effects, the debug menu and fetching.
@DependencyClient
public struct RemoteConfigClient: Sendable {
    public var snapshot: @Sendable () -> RemoteConfigSnapshot = { RemoteConfigSnapshot() }
    /// The current snapshot first, then every change: a fetch or an override.
    public var updates: @Sendable () -> AsyncStream<RemoteConfigSnapshot> = { .finished }
    /// Fetches and activates. Without `force` Firebase serves a recent enough fetch from its cache (12 hours, no limit in
    /// Debug). A failure keeps the previous values and sets `fetchError`; without a backend it does nothing.
    public var refresh: @Sendable (_ force: Bool) async -> Void
    /// `nil` removes the override. Does nothing where overrides are off (App Store builds).
    public var setOverride: @Sendable (_ name: String, _ text: String?) -> Void
    public var removeAllOverrides: @Sendable () -> Void
}

extension RemoteConfigClient: TestDependencyKey {
    /// Reads are harmless and give the defaults; fetching and overriding must be stubbed.
    public static let testValue: RemoteConfigClient = {
        var client = RemoteConfigClient()
        client.snapshot = { RemoteConfigSnapshot() }
        client.updates = { .finished }
        return client
    }()

    /// Nothing is fetched; overrides live in memory.
    public static var previewValue: RemoteConfigClient { .inMemory() }

    /// For previews, mocks and tests: overrides apply at once, `refresh` does nothing.
    public static func inMemory(_ snapshot: RemoteConfigSnapshot = RemoteConfigSnapshot()) -> Self {
        let subject = ValueSubject(snapshot)
        return RemoteConfigClient(
            snapshot: { subject.value },
            updates: { subject.updates() },
            refresh: { _ in },
            setOverride: { name, text in subject.update { $0.overrides[name] = text } },
            removeAllOverrides: { subject.update { $0.overrides = [:] } }
        )
    }
}

extension DependencyValues {
    public var remoteConfig: RemoteConfigClient {
        get { self[RemoteConfigClient.self] }
        set { self[RemoteConfigClient.self] = newValue }
    }
}
