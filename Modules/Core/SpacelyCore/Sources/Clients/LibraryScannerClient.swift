import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
public struct LibraryScannerClient: Sendable {
    /// The first subscriber starts scanning: cached data comes first, then only library changes since last time (or a
    /// full scan). The stream doesn't finish while it's being read: the scanner keeps observing the library. Without
    /// library access the stream stays silent.
    public var updates: @Sendable () -> AsyncStream<LibraryScan> = { .finished }
    /// E.g. after the access level changes.
    public var rescan: @Sendable () async -> Void
}

extension LibraryScannerClient: TestDependencyKey {
    public static let testValue = LibraryScannerClient()

    /// Scans `MediaItem.previewLibrary` in about a second, so both progress and the result are visible.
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
