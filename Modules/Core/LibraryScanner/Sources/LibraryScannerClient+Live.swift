import Persistence
import PhotoLibrary
import SpacelyCore
import SwiftData

extension LibraryScannerClient {
    /// Клиент поверх готового сканера.
    public static func live(scanner: LibraryScanner) -> Self {
        Self(
            updates: { scanner.updates() },
            rescan: { await scanner.rescan() }
        )
    }

    /// Сканер галереи PhotoKit: кэш и история — в `modelContainer` (он один на процесс,
    /// см. `ModelContainer.spacely`), токен изменений — в `UserDefaults`.
    public static func live(modelContainer: ModelContainer) -> Self {
        live(
            scanner: LibraryScanner(
                source: PhotoKitLibrary(),
                cache: ScanCacheStore(modelContainer: modelContainer),
                history: HistoryStore(modelContainer: modelContainer),
                tokens: .userDefaults()
            ))
    }
}
