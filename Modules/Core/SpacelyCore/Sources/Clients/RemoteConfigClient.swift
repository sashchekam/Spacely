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
        let subject = RemoteConfigSubject(snapshot)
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

/// The current snapshot and the streams of its changes.
public final class RemoteConfigSubject: Sendable {
    private struct State {
        var snapshot: RemoteConfigSnapshot
        var subscribers: [UUID: AsyncStream<RemoteConfigSnapshot>.Continuation] = [:]
    }

    private let state: LockIsolated<State>

    public init(_ snapshot: RemoteConfigSnapshot) {
        state = LockIsolated(State(snapshot: snapshot))
    }

    public var value: RemoteConfigSnapshot { state.value.snapshot }

    /// Subscribers get only actual changes, in order: they're sent under the lock.
    public func update(_ change: @Sendable (inout RemoteConfigSnapshot) -> Void) {
        state.withValue { state in
            var snapshot = state.snapshot
            change(&snapshot)
            guard snapshot != state.snapshot else { return }
            state.snapshot = snapshot
            for continuation in state.subscribers.values {
                continuation.yield(snapshot)
            }
        }
    }

    public func updates() -> AsyncStream<RemoteConfigSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: RemoteConfigSnapshot.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [state] _ in
            state.withValue { _ = $0.subscribers.removeValue(forKey: id) }
        }
        state.withValue { state in
            state.subscribers[id] = continuation
            continuation.yield(state.snapshot)
        }
        return stream
    }
}
