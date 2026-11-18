import Foundation
import SpacelyCore
import WidgetKit

extension WidgetSnapshotClient {
    /// Writes the snapshot to the App Group container and reloads widget timelines. Reloads while the app is on screen
    /// don't count against the widget's daily budget, but aren't requested needlessly: the same snapshot is rewritten
    /// at most every `WidgetSnapshotWriter.refreshInterval`, only to update the date.
    public static func live(
        store: WidgetSnapshotStore = .shared,
        now: @escaping @Sendable () -> Date = { Date() },
        reload: @escaping @Sendable () -> Void = { WidgetCenter.shared.reloadAllTimelines() }
    ) -> Self {
        let writer = WidgetSnapshotWriter(store: store, now: now, reload: reload)
        return Self(update: { snapshot in await writer.update(snapshot) })
    }
}

/// Writes snapshots one at a time: the overview sends them in a row while the scanner catches up.
actor WidgetSnapshotWriter {
    /// Rewritten for the date only: the widget uses it to detect stale data.
    static let refreshInterval: TimeInterval = 60 * 60

    private let store: WidgetSnapshotStore
    private let now: @Sendable () -> Date
    private let reload: @Sendable () -> Void

    init(store: WidgetSnapshotStore, now: @escaping @Sendable () -> Date, reload: @escaping @Sendable () -> Void) {
        self.store = store
        self.now = now
        self.reload = reload
    }

    func update(_ snapshot: WidgetSnapshot) {
        // The overview cancels the previous snapshot when it sends a new one.
        guard !Task.isCancelled else { return }
        let date = now()
        if let previous = store.load(), previous.snapshot == snapshot,
            date.timeIntervalSince(previous.date) < Self.refreshInterval
        {
            return
        }
        do {
            try store.save(WidgetSnapshotStore.Record(snapshot: snapshot, date: date))
            reload()
        } catch {
            logger.error("Снимок для виджетов не записан: \(error, privacy: .public)")
        }
    }
}
