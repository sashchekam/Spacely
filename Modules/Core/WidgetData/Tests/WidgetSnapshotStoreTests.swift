import Foundation
import SpacelyCore
import Testing
import os

@testable import WidgetData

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

    /// The scanner catches up and the overview sends the same totals: widgets aren't reloaded needlessly.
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

    /// After an hour the same snapshot is rewritten for the date, so the widget no longer considers it stale.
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

    /// The language applies only after the app restarts, and the totals may stay the same.
    @Test func changedLanguageReloadsWidgets() async {
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let language = OSAllocatedUnfairLock<AppLanguage?>(initialState: nil)
        let client = WidgetSnapshotClient.live(
            store: store, now: { start }, language: { language.withLock { $0 } },
            reload: { reloads.withLock { $0 += 1 } })

        await client.update(.preview)
        language.withLock { $0 = .german }
        await client.update(.preview)

        #expect(store.load()?.language == .german)
        #expect(reloads.withLock { $0 } == 2)
    }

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
