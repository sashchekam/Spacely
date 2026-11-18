import SpacelyCore
import SwiftUI
import WidgetData
import WidgetKit

struct SavingsWidget: Widget {
    /// Stored by the system with every added widget; don't change.
    static let kind = "Savings"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SavingsProvider()) { entry in
            SavingsWidgetView(entry: entry)
                .environment(\.locale, entry.language?.locale() ?? .autoupdatingCurrent)
        }
        .configurationDisplayName(Text("Можно освободить"))
        .description(Text("Сколько места освободит сжатие фото и видео."))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SavingsEntry: TimelineEntry {
    var date: Date
    var content: SavingsWidgetContent
    /// Read by the widget itself on every refresh; `nil` if it couldn't be read.
    var storage: DeviceStorage?
    /// Chosen in the app; `nil` follows the system like the widget's process does. Text and numbers take it from the
    /// environment's locale.
    var language: AppLanguage?
}

extension SavingsEntry {
    /// Shown in the widget gallery before the app has computed anything, and as the placeholder.
    static func preview(date: Date = .now) -> SavingsEntry {
        SavingsEntry(
            date: date,
            content: .summary(.preview, staleSince: nil),
            storage: DeviceStorage(totalCapacity: 128_000_000_000, availableCapacity: 16_000_000_000)
        )
    }
}

struct SavingsProvider: TimelineProvider {
    /// Free space changes without the app: the widget rereads it hourly and notices a stale snapshot. The app pushes
    /// new snapshots itself (`WidgetCenter.reloadAllTimelines`).
    static let refreshInterval: TimeInterval = 60 * 60

    func placeholder(in context: Context) -> SavingsEntry {
        .preview()
    }

    func getSnapshot(in context: Context, completion: @escaping (SavingsEntry) -> Void) {
        let entry = currentEntry()
        if context.isPreview, case .summary = entry.content {
            completion(entry)
        } else if context.isPreview {
            // The widget gallery shows a sample with totals rather than "Open Spacely".
            completion(.preview())
        } else {
            completion(entry)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SavingsEntry>) -> Void) {
        let entry = currentEntry()
        completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(Self.refreshInterval))))
    }

    private func currentEntry() -> SavingsEntry {
        let now = Date.now
        let record = WidgetSnapshotStore.shared.load()
        return SavingsEntry(
            date: now,
            content: SavingsWidgetContent(record: record, now: now),
            storage: try? DeviceStorage.current(),
            language: record?.language
        )
    }
}

#Preview("Маленький", as: .systemSmall) {
    SavingsWidget()
} timeline: {
    SavingsEntry.preview()
    SavingsEntry(date: .now, content: .summary(WidgetSnapshot(access: .full), staleSince: nil), storage: nil)
    SavingsEntry(
        date: .now, content: .summary(.preview, staleSince: .now.addingTimeInterval(-10 * 24 * 3600)),
        storage: nil)
    SavingsEntry(date: .now, content: .welcome, storage: nil)
    SavingsEntry(date: .now, content: .noAccess, storage: nil)
}

#Preview("Средний", as: .systemMedium) {
    SavingsWidget()
} timeline: {
    SavingsEntry.preview()
    SavingsEntry(date: .now, content: .welcome, storage: nil)
}
