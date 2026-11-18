import Foundation
import SpacelyCore
import Testing
import os

@testable import WidgetData

/// Снимок в общем контейнере: запись, чтение и когда виджеты перезагружаются.
struct WidgetSnapshotStoreTests {
    let store = WidgetSnapshotStore(
        fileURL: FileManager.default.temporaryDirectory.appending(path: "WidgetSnapshot-\(UUID().uuidString).json"))
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test func savesAndLoadsRecord() throws {
        #expect(store.load() == nil)
        let record = WidgetSnapshotStore.Record(snapshot: .preview, date: start)
        try store.save(record)
        #expect(store.load() == record)
    }

    /// Без контейнера App Group (сборка без entitlement) запись молча ничего не делает.
    @Test func storeWithoutContainerIsEmpty() throws {
        let store = WidgetSnapshotStore(fileURL: nil)
        try store.save(WidgetSnapshotStore.Record(snapshot: .preview, date: start))
        #expect(store.load() == nil)
    }

    @Test func damagedFileReadsAsEmpty() throws {
        try Data("{".utf8).write(to: #require(store.fileURL))
        #expect(store.load() == nil)
    }

    @Test func newSnapshotIsSavedAndReloadsWidgets() async {
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let client = WidgetSnapshotClient.live(store: store, now: { start }, reload: { reloads.withLock { $0 += 1 } })

        await client.update(.preview)

        #expect(store.load() == WidgetSnapshotStore.Record(snapshot: .preview, date: start))
        #expect(reloads.withLock { $0 } == 1)
    }

    /// Сканер догоняет галерею и обзор присылает те же суммы — виджеты не перезагружаются зря.
    @Test func sameSnapshotWithinIntervalChangesNothing() async {
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let now = OSAllocatedUnfairLock(initialState: start)
        let client = WidgetSnapshotClient.live(
            store: store, now: { now.withLock { $0 } }, reload: { reloads.withLock { $0 += 1 } })

        await client.update(.preview)
        now.withLock { $0 = start.addingTimeInterval(WidgetSnapshotWriter.refreshInterval - 1) }
        await client.update(.preview)

        #expect(store.load()?.date == start)
        #expect(reloads.withLock { $0 } == 1)
    }

    /// Через час тот же снимок перезаписывается ради даты — виджет перестаёт считать его устаревшим.
    @Test func sameSnapshotAfterIntervalRefreshesDate() async {
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let now = OSAllocatedUnfairLock(initialState: start)
        let client = WidgetSnapshotClient.live(
            store: store, now: { now.withLock { $0 } }, reload: { reloads.withLock { $0 += 1 } })

        await client.update(.preview)
        let later = start.addingTimeInterval(WidgetSnapshotWriter.refreshInterval)
        now.withLock { $0 = later }
        await client.update(.preview)

        #expect(store.load()?.date == later)
        #expect(reloads.withLock { $0 } == 2)
    }

    @Test func changedSnapshotReloadsWidgets() async {
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let client = WidgetSnapshotClient.live(store: store, now: { start }, reload: { reloads.withLock { $0 += 1 } })

        await client.update(.preview)
        await client.update(WidgetSnapshot(access: .denied))

        #expect(store.load()?.snapshot == WidgetSnapshot(access: .denied))
        #expect(reloads.withLock { $0 } == 2)
    }

    /// Обзор отменяет снимок, который ещё не записан, когда присылает новый.
    @Test func cancelledUpdateIsSkipped() async {
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let client = WidgetSnapshotClient.live(store: store, now: { start }, reload: { reloads.withLock { $0 += 1 } })

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await client.update(.preview)
        }
        await task.value

        #expect(store.load() == nil)
        #expect(reloads.withLock { $0 } == 0)
    }
}
