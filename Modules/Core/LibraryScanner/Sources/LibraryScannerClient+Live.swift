import Persistence
import PhotoLibrary
import SpacelyCore
import SwiftData

extension LibraryScannerClient {
    public static func live(scanner: LibraryScanner) -> Self {
        Self(
            updates: { scanner.updates() },
            rescan: { await scanner.rescan() }
        )
    }

    /// The cache lives in `modelContainer` (one per process, see `ModelContainer.spacely`), the change token in
    /// `UserDefaults`.
    ///
    /// - Parameter history: the same instance the compression queue writes to; otherwise the scanner won't learn about
    ///   new compressed files until the next library change.
    public static func live(modelContainer: ModelContainer, history: HistoryStore) -> Self {
        live(
            scanner: LibraryScanner(
                source: PhotoKitLibrary(),
                cache: ScanCacheStore(modelContainer: modelContainer),
                history: history,
                tokens: .userDefaults()
            ))
    }
}
