import Foundation
import Persistence
import SpacelyCore
import SwiftData
import TestSupport
import Testing

@testable import LibraryScanner

/// Тесты идут последовательно на общем SwiftData-контейнере (см. `TestContainer`).
@Suite(.serialized, .timeLimit(.minutes(1)))
struct LibraryScannerTests {
    let container: ModelContainer
    let cache: ScanCacheStore
    let history: HistoryStore
    let tokens = ChangeTokenStorage.inMemory()

    init() throws {
        container = try TestContainer.empty()
        cache = ScanCacheStore(modelContainer: container)
        history = HistoryStore(modelContainer: container)
    }

    func makeScanner(_ library: FakeLibrary, batchSize: Int = 2) -> LibraryScanner {
        LibraryScanner(source: library, cache: cache, history: history, tokens: tokens, batchSize: batchSize)
    }

    static let library: [MediaItem] = [
        .sampleVideo(id: "v1"),
        .sampleVideo(id: "v2", duration: 90, fileSize: 600_000_000),
        .samplePhoto(id: "p1"),
        .sampleScreenshot(id: "s1"),
        .sampleProRAW(id: "r1"),
    ]

    /// Первое сканирование и выгрузка приложения: в кэше вся галерея, токен сохранён.
    func scanOnce(_ library: FakeLibrary) async throws {
        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        _ = try #require(await updates.next(phase: .upToDate))
        library.terminateObservers()
    }

    // MARK: - Сканирование с нуля

    @Test func firstScanReadsWholeLibraryWithProgress() async throws {
        let library = FakeLibrary(Self.library)
        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()

        var phases: [LibraryScan.Phase] = []
        var final: LibraryScan?
        while let scan = await updates.next() {
            phases.append(scan.phase)
            if scan.phase == .upToDate {
                final = scan
                break
            }
        }

        let scan = try #require(final)
        #expect(Set(scan.items) == Set(Self.library))
        #expect(phases.contains { if case .scanning(_, 5) = $0 { true } else { false } })
        #expect(library.calls.allAssetIDs == 1)
        #expect(Set(try await cache.items()) == Set(Self.library))
        #expect(tokens.load() == FakeLibrary.encode(0))
    }

    @Test func emptyLibrary() async throws {
        let library = FakeLibrary()
        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        let scan = try #require(await updates.next(phase: .upToDate))
        #expect(scan.items.isEmpty)
        library.terminateObservers()
    }

    // MARK: - Повторный запуск

    @Test func relaunchShowsCacheAndReadsOnlyChanges() async throws {
        let library = FakeLibrary(Self.library)
        try await scanOnce(library)

        let added = MediaItem.samplePhoto(id: "p2")
        var edited = MediaItem.sampleVideo(id: "v1", fileSize: 450_000_000)
        edited.traits = .edited
        library.changeWhileTerminated(upsert: [added, edited], delete: ["s1"])
        let callsBefore = library.calls

        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        let scan = try #require(await updates.next(phase: .upToDate))

        let expected = Set(Self.library.filter { $0.id != "s1" && $0.id != "v1" } + [added, edited])
        #expect(Set(scan.items) == expected)
        #expect(Set(try await cache.items()) == expected)
        // Перечитаны только затронутые файлы, без сканирования с нуля.
        #expect(library.calls.allAssetIDs == callsBefore.allAssetIDs)
        #expect(Set(library.calls.itemIDs.dropFirst(callsBefore.itemIDs.count)) == ["p2", "v1", "s1"])
        #expect(tokens.load() == FakeLibrary.encode(1))
        library.terminateObservers()
    }

    @Test func relaunchWithoutChangesReadsNothing() async throws {
        let library = FakeLibrary(Self.library)
        try await scanOnce(library)
        let callsBefore = library.calls

        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        let scan = try #require(await updates.next(phase: .upToDate))

        #expect(Set(scan.items) == Set(Self.library))
        #expect(library.calls == callsBefore)
        library.terminateObservers()
    }

    @Test func expiredHistoryRescansAndDropsStaleItems() async throws {
        let library = FakeLibrary(Self.library)
        try await scanOnce(library)
        library.changeWhileTerminated(delete: ["p1", "r1"])
        library.expireHistory()

        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        let scan = try #require(await updates.next(phase: .upToDate))

        let expected = Set(Self.library.filter { $0.id != "p1" && $0.id != "r1" })
        #expect(Set(scan.items) == expected)
        #expect(Set(try await cache.items()) == expected)
        #expect(library.calls.allAssetIDs == 2)
        library.terminateObservers()
    }

    @Test func emptyCacheIgnoresSavedToken() async throws {
        let library = FakeLibrary(Self.library)
        try await scanOnce(library)
        try await cache.removeAll()

        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        let scan = try #require(await updates.next(phase: .upToDate))

        #expect(Set(scan.items) == Set(Self.library))
        #expect(library.calls.allAssetIDs == 2)
        library.terminateObservers()
    }

    // MARK: - Изменения на лету

    @Test func liveChangesUpdateItems() async throws {
        let library = FakeLibrary(Self.library)
        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        _ = try #require(await updates.next(phase: .upToDate))

        let added = MediaItem.sampleVideo(id: "v3")
        library.upsert([added])
        let afterInsert = try #require(await updates.next { $0.phase == .upToDate && $0.items.contains(added) })
        #expect(afterInsert.items.count == 6)

        library.delete(["v1", "v3"])
        let afterDelete = try #require(await updates.next { $0.phase == .upToDate && $0.items.count == 4 })
        #expect(!afterDelete.items.contains { $0.id == "v1" || $0.id == "v3" })
        #expect(Set(try await cache.items().map(\.id)) == ["v2", "p1", "s1", "r1"])
        #expect(library.calls.allAssetIDs == 1)
        library.terminateObservers()
    }

    @Test func secondSubscriberGetsCurrentStateWithoutRescan() async throws {
        let library = FakeLibrary(Self.library)
        let scanner = makeScanner(library)
        var first = scanner.updates().makeAsyncIterator()
        _ = try #require(await first.next(phase: .upToDate))

        var second = scanner.updates().makeAsyncIterator()
        let scan = try #require(await second.next(phase: .upToDate))
        #expect(Set(scan.items) == Set(Self.library))
        #expect(library.calls.allAssetIDs == 1)
        library.terminateObservers()
    }

    // MARK: - История сжатий, доступ, сброс

    @Test func filesCreatedBySpacelyAreMarkedButNotCached() async throws {
        try await history.record(
            CompressionRecord(
                originalAssetID: "original", resultAssetID: "v1", kind: .video,
                originalSize: 1_000_000_000, resultSize: 400_000_000, compressedAt: .now))
        let library = FakeLibrary(Self.library)
        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        let scan = try #require(await updates.next(phase: .upToDate))

        let marked = try #require(scan.items.first { $0.id == "v1" })
        #expect(marked.traits.contains(.compressedBySpacely))
        #expect(scan.items.filter { $0.traits.contains(.compressedBySpacely) }.count == 1)
        let cached = try #require(try await cache.items().first { $0.id == "v1" })
        #expect(!cached.traits.contains(.compressedBySpacely))
        library.terminateObservers()
    }

    @Test func newHistoryRecordMarksFileWithoutLibraryChange() async throws {
        let library = FakeLibrary(Self.library)
        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        let before = try #require(await updates.next(phase: .upToDate))
        #expect(!before.items.contains { $0.traits.contains(.compressedBySpacely) })

        // Очередь записала результат в историю раньше, чем сканер увидел изменение галереи.
        try await history.record(
            CompressionRecord(
                originalAssetID: "v2", resultAssetID: "p1", kind: .photo,
                originalSize: 2_500_000, resultSize: 600_000, compressedAt: .now))
        let after = try #require(
            await updates.next { $0.items.contains { $0.traits.contains(.compressedBySpacely) } })

        #expect(after.phase == .upToDate)
        #expect(after.items.filter { $0.traits.contains(.compressedBySpacely) }.map(\.id) == ["p1"])
        #expect(library.calls.allAssetIDs == 1)
        library.terminateObservers()
    }

    @Test func withoutAccessNothingIsRead() async throws {
        let library = FakeLibrary(Self.library, canRead: false)
        let scanner = makeScanner(library)
        let updates = scanner.updates()
        try await Task.sleep(for: .milliseconds(200))

        #expect(library.calls == FakeLibrary.Calls())
        #expect(library.observerCount == 0)
        _ = updates
    }

    @Test func rescanStartsFromScratch() async throws {
        let library = FakeLibrary(Self.library)
        let scanner = makeScanner(library)
        var updates = scanner.updates().makeAsyncIterator()
        _ = try #require(await updates.next(phase: .upToDate))

        await scanner.rescan()
        let scan = try #require(await updates.next(phase: .upToDate))

        #expect(Set(scan.items) == Set(Self.library))
        #expect(library.calls.allAssetIDs == 2)
        #expect(library.observerCount == 1)
        library.terminateObservers()
    }
}

extension AsyncStream<LibraryScan>.Iterator {
    /// Следующее состояние, подходящее под условие; промежуточные пропускаются.
    mutating func next(where predicate: (LibraryScan) -> Bool) async -> LibraryScan? {
        while let scan = await next() {
            if predicate(scan) {
                return scan
            }
        }
        return nil
    }

    mutating func next(phase: LibraryScan.Phase) async -> LibraryScan? {
        await next { $0.phase == phase }
    }
}

extension ChangeTokenStorage {
    /// Токен в памяти теста.
    static func inMemory() -> Self {
        let box = TokenBox()
        return Self(load: { box.value }, save: { box.value = $0 })
    }
}

private final class TokenBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Data?

    var value: Data? {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
