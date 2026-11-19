import Foundation

/// Remote config as the app sees it: fetched values and debug overrides, kept as text and decoded on read.
public struct RemoteConfigSnapshot: Equatable, Sendable {
    public enum Origin: Equatable, Sendable {
        /// Nothing fetched yet: the defaults from `RemoteConfigKeys`.
        case defaults
        /// Activated in an earlier launch; this launch's fetch hasn't finished yet.
        case cache(fetchedAt: Date)
        /// The server answered in this launch. `fetchedAt` may be earlier: Firebase serves a fresh enough fetch from
        /// its cache.
        case server(fetchedAt: Date)
    }

    public enum Source: Equatable, Sendable {
        case override
        case remote
        case defaultValue
    }

    /// Activated values by parameter name.
    public var remote: [String: String]
    /// From the debug menu and `-SpacelyRemoteConfig`; always empty in App Store builds.
    public var overrides: [String: String]
    public var origin: Origin
    /// A backend is set up: Firebase with `GoogleService-Info.plist` in the bundle.
    public var canFetch: Bool
    /// The last fetch failed: `Error.logSummary` and the description, for the debug menu. The values are from before it.
    public var fetchError: String?

    public init(
        remote: [String: String] = [:], overrides: [String: String] = [:], origin: Origin = .defaults,
        canFetch: Bool = false, fetchError: String? = nil
    ) {
        self.remote = remote
        self.overrides = overrides
        self.origin = origin
        self.canFetch = canFetch
        self.fetchError = fetchError
    }

    /// The override, then the fetched value, then the default; text that doesn't decode falls through to the next.
    public subscript<Value>(key key: RemoteConfigKey<Value>) -> Value {
        if let text = overrides[key.name], let value = Value(remoteConfigString: text) {
            return value
        }
        if let text = remote[key.name], let value = Value(remoteConfigString: text) {
            return value
        }
        return key.defaultValue
    }

    public subscript<Value>(_ keyPath: KeyPath<RemoteConfigKeys, RemoteConfigKey<Value>>) -> Value {
        self[key: RemoteConfigKeys.catalog[keyPath: keyPath]]
    }

    /// The text the app uses and where it comes from, by the same rules as the typed subscript.
    public func resolved(_ descriptor: RemoteConfigKeyDescriptor) -> (text: String, source: Source) {
        if let text = overrides[descriptor.name], case .success(let value) = descriptor.normalize(text) {
            return (value, .override)
        }
        if let text = remote[descriptor.name], case .success(let value) = descriptor.normalize(text) {
            return (value, .remote)
        }
        return (descriptor.defaultValue, .defaultValue)
    }

    /// `snapshot.override(\.demoLimit, 3)`; `nil` removes the override.
    public mutating func override<Value>(_ keyPath: KeyPath<RemoteConfigKeys, RemoteConfigKey<Value>>, _ value: Value?)
    {
        overrides[RemoteConfigKeys.catalog[keyPath: keyPath].name] = value?.remoteConfigString
    }
}

extension RemoteConfigSnapshot {
    /// Parameter texts from a JSON object, as Firebase keeps them: strings as is, other values as JSON.
    ///
    /// `{"demo_limit": 3, "demo_banner": {"title": "Hi"}}` → `["demo_limit": "3", "demo_banner": "{\"title\":\"Hi\"}"]`.
    public static func texts(fromJSON json: String) -> [String: String]? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
            return nil
        }
        var texts: [String: String] = [:]
        for (name, value) in object {
            if let string = value as? String {
                texts[name] = string
            } else if let data = try? JSONSerialization.data(
                withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]),
                let text = String(data: data, encoding: .utf8)
            {
                texts[name] = text
            }
        }
        return texts
    }
}
