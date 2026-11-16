import Persistence
import SwiftData

/// Общий in-memory контейнер SwiftData для тестов.
///
/// На iOS 17 два `ModelContainer` с одной схемой в одном процессе ломают друг другу сохранение
/// (ошибка 134020), поэтому в тестовом бандле контейнер один, а тесты с ним идут последовательно:
/// объедини их в `@Suite(.serialized)`.
public enum TestContainer {
    private static let shared = Result { try ModelContainer.spacely(inMemory: true) }

    /// Общий контейнер, очищенный от данных предыдущих тестов.
    public static func empty() throws -> ModelContainer {
        let container = try shared.get()
        try container.removeAllRecords()
        return container
    }
}
