import Persistence
import SwiftData

/// Shared in-memory SwiftData container for tests.
///
/// On iOS 17 two `ModelContainer`s with the same schema in one process break each other's saves (error 134020), so a
/// test bundle has one container and its tests run serially: group them in `@Suite(.serialized)`.
public enum TestContainer {
    private static let shared = Result { try ModelContainer.spacely(inMemory: true) }

    /// Cleared of previous tests' data.
    public static func empty() throws -> ModelContainer {
        let container = try shared.get()
        try container.removeAllRecords()
        return container
    }
}
