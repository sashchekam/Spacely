import Foundation
import PhotoLibrary
import SpacelyCore

/// In-memory library with change history, like `PhotoKitLibrary` but driven by the test.
final class FakeLibrary: MediaLibrarySource, @unchecked Sendable {
    struct Calls: Equatable {
        /// Number of full scans.
        var allAssetIDs = 0
        var itemIDs: [String] = []
    }

    private let lock = NSLock()
    private var assets: [String: MediaItem]
    private var token = 0
    private var history: [(token: Int, ids: Set<String>)] = []
    private var isHistoryExpired = false
    private var access: Bool
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var _calls = Calls()

    init(_ items: [MediaItem] = [], canRead: Bool = true) {
        assets = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        access = canRead
    }

    var calls: Calls { lock.withLock { _calls } }
    var observerCount: Int { lock.withLock { observers.count } }

    // MARK: - User actions

    func upsert(_ items: [MediaItem]) {
        change(Set(items.map(\.id))) {
            for item in items {
                assets[item.id] = item
            }
        }
    }

    func delete(_ ids: [String]) {
        change(Set(ids)) {
            for id in ids {
                assets[id] = nil
            }
        }
    }

    /// Changes without notifications, while the app isn't running.
    func changeWhileTerminated(upsert items: [MediaItem] = [], delete ids: [String] = []) {
        lock.withLock {
            for item in items {
                assets[item.id] = item
            }
            for id in ids {
                assets[id] = nil
            }
            record(Set(items.map(\.id) + ids))
        }
    }

    /// The change history can no longer be read (like an expired `PHPersistentChangeToken`).
    func expireHistory() {
        lock.withLock { isHistoryExpired = true }
    }

    /// The app is terminated: observers detach and the scanner loop ends.
    func terminateObservers() {
        let continuations = lock.withLock {
            defer { observers = [:] }
            return Array(observers.values)
        }
        continuations.forEach { $0.finish() }
    }

    private func change(_ ids: Set<String>, _ mutate: () -> Void) {
        let continuations = lock.withLock {
            mutate()
            record(ids)
            return Array(observers.values)
        }
        continuations.forEach { $0.yield() }
    }

    private func record(_ ids: Set<String>) {
        token += 1
        history.append((token, ids))
    }

    // MARK: - MediaLibrarySource

    var canRead: Bool { lock.withLock { access } }

    func currentChangeToken() async -> Data? {
        lock.withLock { Self.encode(token) }
    }

    func allAssetIDs() async -> [String] {
        lock.withLock {
            _calls.allAssetIDs += 1
            return assets.keys.sorted()
        }
    }

    func items(for ids: [String]) async -> [MediaItem] {
        lock.withLock {
            _calls.itemIDs += ids
            return ids.compactMap { assets[$0] }
        }
    }

    func changes(since data: Data) async throws -> LibraryChanges {
        try lock.withLock {
            guard !isHistoryExpired, let since = Self.decode(data) else { throw FakeLibraryError.historyExpired }
            let ids = history.filter { $0.token > since }.reduce(into: Set<String>()) { $0.formUnion($1.ids) }
            return LibraryChanges(assetIDs: ids, token: Self.encode(token))
        }
    }

    func changeNotifications() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        lock.withLock { observers[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            _ = self.lock.withLock { self.observers.removeValue(forKey: id) }
        }
        return stream
    }

    static func encode(_ token: Int) -> Data { Data(String(token).utf8) }
    static func decode(_ data: Data) -> Int? { Int(String(decoding: data, as: UTF8.self)) }
}

enum FakeLibraryError: Error {
    case historyExpired
}
