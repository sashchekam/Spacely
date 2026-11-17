import Dependencies
import DependenciesMacros
import Foundation

/// Сканер галереи. Живая реализация — `LibraryScannerClient.live(modelContainer:history:)` в модуле `LibraryScanner`.
@DependencyClient
public struct LibraryScannerClient: Sendable {
    /// Текущее состояние сканера и все следующие изменения.
    ///
    /// Первый подписчик запускает сканирование: сначала приходят данные из кэша, затем — только изменения
    /// галереи с прошлого раза (или сканирование с нуля). Поток не завершается, пока его читают: сканер
    /// следит за галереей. Без доступа к галерее поток молчит.
    public var updates: @Sendable () -> AsyncStream<LibraryScan> = { .finished }
    /// Забыть кэш и просканировать галерею заново (например, после смены доступа).
    public var rescan: @Sendable () async -> Void
}

extension LibraryScannerClient: TestDependencyKey {
    public static let testValue = LibraryScannerClient()

    /// Сканирование `MediaItem.previewLibrary` за ~1 с — видно и прогресс, и итог.
    public static let previewValue = LibraryScannerClient(
        updates: {
            AsyncStream { continuation in
                let task = Task {
                    let items = MediaItem.previewLibrary
                    let steps = 4
                    for step in 0..<steps {
                        let processed = items.count * step / steps
                        continuation.yield(
                            LibraryScan(
                                phase: .scanning(processed: processed, total: items.count),
                                items: Array(items.prefix(processed))
                            ))
                        try? await Task.sleep(for: .milliseconds(250))
                    }
                    continuation.yield(LibraryScan(phase: .upToDate, items: items))
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        },
        rescan: { }
    )
}

extension DependencyValues {
    public var libraryScanner: LibraryScannerClient {
        get { self[LibraryScannerClient.self] }
        set { self[LibraryScannerClient.self] = newValue }
    }
}
