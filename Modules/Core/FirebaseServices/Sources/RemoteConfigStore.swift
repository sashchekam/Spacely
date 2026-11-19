import Dependencies
import Foundation
import SpacelyCore
import os

/// Supplies activated parameter values: Firebase in the app, a fake in tests.
public protocol RemoteConfigFetcher: Sendable {
    /// Fetches and activates. Without `force` a recent enough fetch may be served from the backend's cache.
    func fetch(force: Bool) async throws -> RemoteConfigFetch
}

public struct RemoteConfigFetch: Codable, Equatable, Sendable {
    /// Every activated parameter as text.
    public var values: [String: String]
    public var fetchedAt: Date

    public init(values: [String: String], fetchedAt: Date) {
        self.values = values
        self.fetchedAt = fetchedAt
    }
}

/// Remote config of the process: fetched values over the defaults, local overrides over both. One instance, created in
/// `AppDependencies`.
///
/// The last activated values are mirrored to `Activated.json`: Firebase loads its own cache asynchronously, and the
/// first frame must already use them. Overrides (`Overrides.json`) are kept only where they're allowed (Debug); those
/// from `-SpacelyRemoteConfig` live in memory and aren't saved.
public final class RemoteConfigStore: Sendable {
    private struct Overrides {
        var saved: [String: String]
        var launch: [String: String]

        var merged: [String: String] { saved.merging(launch) { _, launch in launch } }
    }

    private let fetcher: (any RemoteConfigFetcher)?
    private let directory: URL?
    private let allowsOverrides: Bool
    private let keys: [RemoteConfigKeyDescriptor]
    private let subject: ValueSubject<RemoteConfigSnapshot>
    private let overrides: LockIsolated<Overrides>
    private let refreshTask = LockIsolated<Task<Void, Never>?>(nil)

    /// - Parameters:
    ///   - fetcher: `nil` without a backend (no `GoogleService-Info.plist`): the defaults and overrides only.
    ///   - directory: Where the activated values and overrides are kept; `nil` keeps them in memory.
    ///   - allowsOverrides: Off in App Store builds: saved overrides are ignored and new ones aren't accepted.
    ///   - launchOverrides: From `-SpacelyRemoteConfig`; they win over saved ones.
    public init(
        fetcher: (any RemoteConfigFetcher)?, directory: URL?, allowsOverrides: Bool,
        launchOverrides: [String: String] = [:], keys: [RemoteConfigKeyDescriptor] = RemoteConfigKeys.all
    ) {
        self.fetcher = fetcher
        self.directory = directory
        self.allowsOverrides = allowsOverrides
        self.keys = keys
        let overrides = Overrides(
            saved: allowsOverrides ? Self.read([String: String].self, from: directory, file: .overrides) ?? [:] : [:],
            launch: allowsOverrides ? launchOverrides : [:]
        )
        self.overrides = LockIsolated(overrides)
        let cached = Self.read(RemoteConfigFetch.self, from: directory, file: .activated)
        subject = ValueSubject(
            RemoteConfigSnapshot(
                remote: cached?.values ?? [:],
                overrides: overrides.merged,
                origin: cached.map { .cache(fetchedAt: $0.fetchedAt) } ?? .defaults,
                canFetch: fetcher != nil
            ))
    }

    public var snapshot: RemoteConfigSnapshot { subject.value }

    public func updates() -> AsyncStream<RemoteConfigSnapshot> {
        subject.updates()
    }

    /// A call during a refresh waits for that refresh instead of starting another.
    public func refresh(force: Bool) async {
        guard let fetcher else { return }
        let task = refreshTask.withValue { current in
            if let current { return current }
            let task = Task {
                await self.fetch(with: fetcher, force: force)
                self.refreshTask.setValue(nil)
            }
            current = task
            return task
        }
        await task.value
    }

    public func setOverride(name: String, text: String?) {
        guard allowsOverrides else { return }
        overrides.withValue { overrides in
            overrides.saved[name] = text
            overrides.launch[name] = nil
            save(overrides.saved, file: .overrides)
            let merged = overrides.merged
            // Under the overrides lock: two quick changes reach subscribers in order.
            subject.update { $0.overrides = merged }
        }
    }

    public func removeAllOverrides() {
        guard allowsOverrides else { return }
        overrides.withValue { overrides in
            overrides = Overrides(saved: [:], launch: [:])
            save([String: String](), file: .overrides)
            subject.update { $0.overrides = [:] }
        }
    }

    private func fetch(with fetcher: any RemoteConfigFetcher, force: Bool) async {
        Logger.remoteConfig.info("Fetching, force: \(force, privacy: .public)")
        do {
            let fetch = try await fetcher.fetch(force: force)
            check(fetch.values)
            subject.update { snapshot in
                snapshot.remote = fetch.values
                snapshot.origin = .server(fetchedAt: fetch.fetchedAt)
                snapshot.fetchError = nil
            }
            save(fetch, file: .activated)
            Logger.remoteConfig.notice(
                "Activated \(fetch.values.count, privacy: .public) values fetched at \(fetch.fetchedAt, privacy: .public)"
            )
        } catch {
            Logger.remoteConfig.error("Fetch failed: \(error.logSummary, privacy: .public)")
            // Not a log: Firebase's description carries the server's answer ("API key not valid"), which helps set up.
            let message = "\(error.logSummary): \(error.localizedDescription)"
            subject.update { $0.fetchError = message }
        }
    }

    /// A value of the wrong type is logged once here; reads fall back to the default silently.
    private func check(_ values: [String: String]) {
        for key in keys {
            guard let text = values[key.name], case .failure(let error) = key.normalize(text) else { continue }
            Logger.remoteConfig.error(
                "\(key.name, privacy: .public) isn't \(error.kind.rawValue, privacy: .public): \(error.details ?? "", privacy: .public)"
            )
        }
        let unknown = Set(values.keys).subtracting(keys.map(\.name))
        if !unknown.isEmpty {
            // Normal: parameters of newer versions.
            Logger.remoteConfig.debug(
                "Unknown parameters: \(unknown.sorted().joined(separator: ", "), privacy: .public)")
        }
    }
}

// MARK: - Files

extension RemoteConfigStore {
    private enum File: String {
        case activated = "Activated.json"
        case overrides = "Overrides.json"
    }

    private static func read<Value: Decodable>(_ type: Value.Type, from directory: URL?, file: File) -> Value? {
        guard let url = directory?.appending(component: file.rawValue),
            let data = try? Data(contentsOf: url)
        else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            Logger.remoteConfig.error(
                "Can't read \(file.rawValue, privacy: .public): \(error.logSummary, privacy: .public)")
            return nil
        }
    }

    private func save(_ value: some Encodable, file: File) {
        guard let directory else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: directory.appending(component: file.rawValue), options: .atomic)
        } catch {
            Logger.remoteConfig.error(
                "Can't save \(file.rawValue, privacy: .public): \(error.logSummary, privacy: .public)")
        }
    }
}

extension RemoteConfigClient {
    public static func live(store: RemoteConfigStore) -> Self {
        RemoteConfigClient(
            snapshot: { store.snapshot },
            updates: { store.updates() },
            refresh: { force in await store.refresh(force: force) },
            setOverride: { name, text in store.setOverride(name: name, text: text) },
            removeAllOverrides: { store.removeAllOverrides() }
        )
    }
}
