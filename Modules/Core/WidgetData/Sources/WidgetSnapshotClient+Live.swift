import Foundation
import SpacelyCore
import WidgetKit

extension WidgetSnapshotClient {
    /// Снимок — в общий контейнер App Group, затем перезагрузка таймлайнов виджетов. Пока приложение на экране,
    /// перезагрузки не тратят дневной лимит виджета, но и без нужды их не просим: тот же снимок перезаписывается
    /// не чаще `WidgetSnapshotWriter.refreshInterval` — только чтобы обновить дату.
    ///
    /// - Parameters:
    ///   - now: часы (в тестах — свои).
    ///   - reload: перезагрузить виджеты; по умолчанию — все виджеты приложения.
    public static func live(
        store: WidgetSnapshotStore = .shared,
        now: @escaping @Sendable () -> Date = { Date() },
        reload: @escaping @Sendable () -> Void = { WidgetCenter.shared.reloadAllTimelines() }
    ) -> Self {
        let writer = WidgetSnapshotWriter(store: store, now: now, reload: reload)
        return Self(update: { snapshot in await writer.update(snapshot) })
    }
}

/// Пишет снимки по одному: обзор присылает их подряд, пока сканер догоняет галерею.
actor WidgetSnapshotWriter {
    /// Тот же снимок перезаписывается не чаще раза в час — ради даты: по ней виджет замечает устаревшие данные.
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
        // Обзор отменяет предыдущий снимок, когда присылает новый.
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
