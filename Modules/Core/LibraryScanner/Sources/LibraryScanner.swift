import Foundation
import Persistence
import PhotoLibrary
import SpacelyCore
import os

/// Reads library metadata, caches it and keeps it up to date.
///
/// - The first subscriber starts the work: cached data is published first, then the scanner catches up with the library
///   via the change history since last time, or with a full scan if the history can't be read.
/// - Then it observes the library while the process lives and rereads only the affected files on each change.
/// - `compressedBySpacely` comes from the compression history and isn't cached. The history is reread on every change
///   (`HistoryStore.changes()`), so a file just created by the queue is marked right away.
///
/// Savings totals aren't computed here: they depend on the user's settings (`LibrarySummary`).
public actor LibraryScanner {
    private let source: any MediaLibrarySource
    private let cache: ScanCacheStore
    private let history: HistoryStore
    private let tokens: ChangeTokenStorage
    private let batchSize: Int
    private let logger = Logger(subsystem: "Spacely", category: "LibraryScanner")

    /// In-memory copy of the cache.
    private var items: [String: MediaItem] = [:]
    private var compressedIDs: Set<String> = []
    /// `nil` while there's nothing to publish yet.
    private var phase: LibraryScan.Phase?
    private var subscribers: [UUID: AsyncStream<LibraryScan>.Continuation] = [:]
    private var task: Task<Void, Never>?
    private var historyTask: Task<Void, Never>?

    /// - Parameter batchSize: files read and saved at a time; progress is published after each batch.
    public init(
        source: any MediaLibrarySource,
        cache: ScanCacheStore,
        history: HistoryStore,
        tokens: ChangeTokenStorage,
        batchSize: Int = 500
    ) {
        self.source = source
        self.cache = cache
        self.history = history
        self.tokens = tokens
        self.batchSize = max(1, batchSize)
    }

    /// Only the latest state matters to a subscriber; intermediate ones are dropped.
    public nonisolated func updates() -> AsyncStream<LibraryScan> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: LibraryScan.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { _ in
            Task { await self.unsubscribe(id) }
        }
        Task { await self.subscribe(id, continuation) }
        return stream
    }

    public func rescan() async {
        while let running = task {
            running.cancel()
            await running.value
            if task == running {
                task = nil
            }
        }
        items = [:]
        phase = nil
        tokens.save(nil)
        do {
            try await cache.removeAll()
        } catch {
            logger.error("Не удалось очистить кэш сканера: \(String(describing: error), privacy: .public)")
        }
        startIfNeeded()
    }

    // MARK: - Subscribers

    private func subscribe(_ id: UUID, _ continuation: AsyncStream<LibraryScan>.Continuation) {
        subscribers[id] = continuation
        if let scan = snapshot() {
            continuation.yield(scan)
        }
        observeHistoryIfNeeded()
        startIfNeeded()
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    private func publish(_ phase: LibraryScan.Phase) {
        self.phase = phase
        guard !subscribers.isEmpty, let scan = snapshot() else { return }
        for (id, continuation) in subscribers {
            if case .terminated = continuation.yield(scan) {
                subscribers[id] = nil
            }
        }
    }

    private func snapshot() -> LibraryScan? {
        guard let phase else { return nil }
        let items = items.values.map { item in
            guard compressedIDs.contains(item.id) else { return item }
            var marked = item
            marked.traits.insert(.compressedBySpacely)
            return marked
        }
        return LibraryScan(phase: phase, items: items)
    }

    // MARK: - Compression history

    private func observeHistoryIfNeeded() {
        guard historyTask == nil else { return }
        let changes = history.changes()
        historyTask = Task { [weak self] in
            for await _ in changes {
                await self?.historyDidChange()
            }
        }
    }

    private func historyDidChange() async {
        let ids = await loadCompressedIDs()
        guard ids != compressedIDs else { return }
        compressedIDs = ids
        if let phase {
            publish(phase)
        }
    }

    // MARK: - Work

    private func startIfNeeded() {
        guard task == nil, !subscribers.isEmpty else { return }
        task = Task { await run() }
    }

    private func run() async {
        defer { task = nil }
        guard source.canRead else {
            logger.info("Нет доступа к галерее — сканирование не запущено")
            return
        }
        // Subscribe before reading changes, so anything happening during the scan arrives as a notification.
        let notifications = source.changeNotifications()
        await loadCache()
        if !items.isEmpty {
            publish(.updating)
        }
        await synchronize()
        for await _ in notifications {
            guard !Task.isCancelled else { break }
            publish(.updating)
            await synchronize()
        }
    }

    private func synchronize() async {
        // An empty cache with a saved token (the cache was reset) isn't a reason to trust the token.
        if let token = tokens.load(), !items.isEmpty {
            do {
                let changes = try await source.changes(since: token)
                await apply(changes)
                publish(.upToDate)
                return
            } catch {
                logger.notice(
                    "История изменений недоступна, сканирование с нуля: \(String(describing: error), privacy: .public)"
                )
            }
        }
        await scanAll()
        if !Task.isCancelled {
            publish(.upToDate)
        }
    }

    /// Files that weren't found are removed.
    private func apply(_ changes: LibraryChanges) async {
        compressedIDs = await loadCompressedIDs()
        var found: [MediaItem] = []
        for chunk in Array(changes.assetIDs).chunked(into: batchSize) {
            found += await source.items(for: chunk)
        }
        let removed = changes.assetIDs.subtracting(found.map(\.id))
        for item in found {
            items[item.id] = item
        }
        for id in removed {
            items[id] = nil
        }
        if await persist(upserting: found, removing: removed) {
            tokens.save(changes.token)
        }
        if !changes.assetIDs.isEmpty {
            logger.info("Изменения галереи: \(found.count) обновлено, \(removed.count) удалено")
        }
    }

    /// The cache stays on screen until files are reread; at the end everything no longer in the library is removed.
    private func scanAll() async {
        let start = ContinuousClock.now
        // Take the token before reading: changes during the scan go to the next sync.
        let token = await source.currentChangeToken()
        compressedIDs = await loadCompressedIDs()
        let ids = await source.allAssetIDs()
        var seen = Set<String>(minimumCapacity: ids.count)
        var persisted = true
        var processed = 0
        publish(.scanning(processed: 0, total: ids.count))
        for chunk in ids.chunked(into: batchSize) {
            guard !Task.isCancelled else { return }
            let found = await source.items(for: chunk)
            for item in found {
                items[item.id] = item
                seen.insert(item.id)
            }
            persisted = await persist(upserting: found, removing: []) && persisted
            processed += chunk.count
            publish(.scanning(processed: processed, total: ids.count))
        }
        let stale = Set(items.keys).subtracting(seen)
        for id in stale {
            items[id] = nil
        }
        persisted = await persist(upserting: [], removing: stale) && persisted
        if persisted {
            tokens.save(token)
        }
        let elapsed = ContinuousClock.now - start
        logger.info(
            "Сканирование с нуля: \(ids.count) файлов за \(elapsed.formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))), privacy: .public)"
        )
    }

    // MARK: - Storage

    private func loadCache() async {
        do {
            items = Dictionary(try await cache.items().map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        } catch {
            logger.error("Не удалось прочитать кэш сканера: \(String(describing: error), privacy: .public)")
            items = [:]
        }
        compressedIDs = await loadCompressedIDs()
    }

    /// `false` if the cache wasn't updated; then the token isn't saved and the changes will be applied again.
    private func persist(upserting found: [MediaItem], removing removed: Set<String>) async -> Bool {
        do {
            try await cache.upsert(found)
            try await cache.remove(ids: Array(removed))
            return true
        } catch {
            logger.error("Не удалось обновить кэш сканера: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    private func loadCompressedIDs() async -> Set<String> {
        do {
            return try await history.compressedAssetIDs()
        } catch {
            logger.error("Не удалось прочитать историю сжатий: \(String(describing: error), privacy: .public)")
            return compressedIDs
        }
    }
}

extension Array {
    fileprivate func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
