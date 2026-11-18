import Foundation
import SpacelyCore

/// Что показывает виджет «Можно освободить» — по снимку приложения и текущей дате.
public enum SavingsWidgetContent: Equatable, Sendable {
    /// Сумм ещё нет: приложение не открывали или не спрашивали о доступе к галерее. Касание — онбординг.
    case welcome
    /// Доступ к галерее запрещён — сумм нет. Касание — обзор с заглушкой «Открыть Настройки».
    case noAccess
    /// Суммы обзора. `staleSince` — дата снимка, если он старше `staleInterval`: приложение давно
    /// не открывали, и виджет подписывает, на какой день это число.
    case summary(WidgetSnapshot, staleSince: Date?)

    /// Неделя: галерея за это время могла заметно измениться, а виджет сам её не сканирует.
    public static let staleInterval: TimeInterval = 7 * 24 * 60 * 60

    public init(record: WidgetSnapshotStore.Record?, now: Date) {
        guard let record else {
            self = .welcome
            return
        }
        switch record.snapshot.access {
        case .notDetermined:
            self = .welcome
        case .denied, .restricted:
            self = .noAccess
        case .full, .limited:
            let isStale = now.timeIntervalSince(record.date) >= Self.staleInterval
            self = .summary(record.snapshot, staleSince: isStale ? record.date : nil)
        }
    }
}
