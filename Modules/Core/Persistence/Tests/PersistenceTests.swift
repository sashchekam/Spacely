import Foundation
import SwiftData
import Testing

@testable import Persistence

/// Все тесты хранилища идут последовательно на одном контейнере: на iOS 17 два контейнера
/// с одной схемой в одном процессе ломают друг другу сохранение (см. `ModelContainer.spacely`).
@Suite(.serialized) struct PersistenceTests {}

enum TestContainer {
    private static let shared = Result { try ModelContainer.spacely(inMemory: true) }

    /// Общий in-memory контейнер, очищенный от данных предыдущих тестов.
    static func empty() throws -> ModelContainer {
        let container = try shared.get()
        let context = ModelContext(container)
        for model in SchemaV1.models {
            try context.delete(model: model)
        }
        try context.save()
        return container
    }
}
