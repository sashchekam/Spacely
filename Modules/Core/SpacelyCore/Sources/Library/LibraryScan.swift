import Foundation

/// Состояние сканера галереи: что уже известно и чем он занят.
public struct LibraryScan: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// Сканирование с нуля (первый запуск или устаревший токен изменений): обработано N из M.
        case scanning(processed: Int, total: Int)
        /// Применяются изменения галереи с прошлого раза; `items` — данные из кэша.
        case updating
        /// Данные актуальны; сканер следит за изменениями галереи.
        case upToDate
    }

    public var phase: Phase
    /// Все известные файлы галереи, включая несжимаемые (GIF) и исключённые по умолчанию. Порядок не задан.
    public var items: [MediaItem]

    public init(phase: Phase, items: [MediaItem]) {
        self.phase = phase
        self.items = items
    }
}

extension LibraryScan.Phase {
    /// Доля выполнения для индикатора, 0…1; `nil` — прогресс не измеряется.
    public var fractionCompleted: Double? {
        guard case .scanning(let processed, let total) = self else { return nil }
        return total > 0 ? min(1, Double(processed) / Double(total)) : 1
    }
}
