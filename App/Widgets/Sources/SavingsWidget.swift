import SpacelyCore
import SwiftUI
import WidgetData
import WidgetKit

/// «Можно освободить ≈ X»: маленький — сумма и хранилище, средний — ещё и действия с иконки приложения
/// (категории и «Выбрать вручную»).
struct SavingsWidget: Widget {
    /// Хранится системой вместе с добавленными виджетами — не меняй.
    static let kind = "Savings"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SavingsProvider()) { entry in
            SavingsWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("Можно освободить"))
        .description(Text("Сколько места освободит сжатие фото и видео."))
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SavingsEntry: TimelineEntry {
    var date: Date
    var content: SavingsWidgetContent
    /// Объём и свободное место — виджет читает их сам при каждом обновлении; `nil` — не прочитались.
    var storage: DeviceStorage?
}

extension SavingsEntry {
    /// Как на макетах обзора: галерея виджетов, пока приложение ничего не посчитало, и заготовка (placeholder).
    static func preview(date: Date = .now) -> SavingsEntry {
        SavingsEntry(
            date: date,
            content: .summary(.preview, staleSince: nil),
            storage: DeviceStorage(totalCapacity: 128_000_000_000, availableCapacity: 16_000_000_000)
        )
    }
}

struct SavingsProvider: TimelineProvider {
    /// Свободное место меняется и без приложения: виджет перечитывает его раз в час и заодно замечает,
    /// что снимок устарел. Новый снимок приложение присылает само (`WidgetCenter.reloadAllTimelines`).
    static let refreshInterval: TimeInterval = 60 * 60

    func placeholder(in context: Context) -> SavingsEntry {
        .preview()
    }

    func getSnapshot(in context: Context, completion: @escaping (SavingsEntry) -> Void) {
        let entry = currentEntry()
        if context.isPreview, case .summary = entry.content {
            completion(entry)
        } else if context.isPreview {
            // В галерее виджетов — пример с суммами, а не «Откройте Spacely».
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
        return SavingsEntry(
            date: now,
            content: SavingsWidgetContent(record: WidgetSnapshotStore.shared.load(), now: now),
            storage: try? DeviceStorage.current()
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
