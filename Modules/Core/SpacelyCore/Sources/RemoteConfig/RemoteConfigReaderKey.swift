import Dependencies
import Foundation
import Sharing

/// Reads remote config through `RemoteConfigClient` and follows its updates. Created by `.remoteConfig(\.name)` and
/// `.remoteConfigSnapshot`.
public struct RemoteConfigReaderKey<Value: Equatable & Sendable>: SharedReaderKey {
    public let id: String
    private let read: @Sendable (RemoteConfigSnapshot) -> Value
    private let client: RemoteConfigClient

    init(id: String, read: @escaping @Sendable (RemoteConfigSnapshot) -> Value) {
        @Dependency(\.remoteConfig)
        var client
        self.id = id
        self.read = read
        self.client = client
    }

    public func load(context: LoadContext<Value>, continuation: LoadContinuation<Value>) {
        continuation.resume(returning: read(client.snapshot()))
    }

    public func subscribe(context: LoadContext<Value>, subscriber: SharedSubscriber<Value>) -> SharedSubscription {
        let task = Task { [client, read] in
            // An override of another parameter changes the snapshot but not this value.
            var last = read(client.snapshot())
            for await snapshot in client.updates() {
                let value = read(snapshot)
                guard value != last else { continue }
                last = value
                subscriber.yield(value)
            }
        }
        return SharedSubscription { task.cancel() }
    }
}

extension SharedReaderKey {
    /// A remote config parameter: `@SharedReader(.remoteConfig(\.demoLimit)) var limit`.
    public static func remoteConfig<Value>(_ keyPath: KeyPath<RemoteConfigKeys, RemoteConfigKey<Value>>) -> Self
    where Self == RemoteConfigReaderKey<Value>.Default {
        let key = RemoteConfigKeys.catalog[keyPath: keyPath]
        return Self[RemoteConfigReaderKey(id: "remoteConfig.\(key.name)") { $0[key: key] }, default: key.defaultValue]
    }
}

extension SharedReaderKey where Self == RemoteConfigReaderKey<RemoteConfigSnapshot>.Default {
    /// All of remote config, for the debug menu.
    public static var remoteConfigSnapshot: Self {
        Self[RemoteConfigReaderKey(id: "remoteConfig") { $0 }, default: RemoteConfigSnapshot()]
    }
}
