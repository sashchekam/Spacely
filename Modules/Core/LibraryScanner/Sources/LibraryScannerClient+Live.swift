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

    /// Сканер галереи PhotoKit: кэш — в `modelContainer` (он один на процесс, см. `ModelContainer.spacely`),
    /// токен изменений — в `UserDefaults`.
    ///
    /// - Parameter history: тот же экземпляр, в который пишет очередь сжатия, — иначе сканер не узнает
    ///   о новых сжатых файлах до следующего изменения галереи.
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
