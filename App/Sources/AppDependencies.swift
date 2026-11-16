import ComposableArchitecture
import LibraryScanner
import Persistence
import PhotoLibrary
import SpacelyCore
import SwiftData

/// Composition root: здесь живые реализации из Core-модулей подставляются в клиенты зависимостей,
/// объявленные в SpacelyCore. Фичи видят только интерфейсы.
enum AppDependencies {
    static func prepare(_ options: LaunchOptions) {
        prepareDependencies { values in
            #if DEBUG
                if options.useMocks {
                    // Все клиенты отдают previewValue — фейковые данные без доступа к галерее.
                    values.context = .preview
                    return
                }
            #endif
            let modelContainer = makeModelContainer()
            values.photoLibrary = .live()
            values.libraryScanner = .live(modelContainer: modelContainer)
        }
    }

    /// Единственный контейнер SwiftData в процессе (см. `ModelContainer.spacely`).
    ///
    /// Если хранилище на диске не открывается, приложение работает с хранилищем в памяти: кэш сканера
    /// пересоберётся, а очередь и история до следующего запуска не сохранятся.
    private static func makeModelContainer() -> ModelContainer {
        do {
            return try ModelContainer.spacely()
        } catch {
            print("[Spacely] Хранилище недоступно, работаем в памяти: \(error)")
            do {
                return try ModelContainer.spacely(inMemory: true)
            } catch {
                fatalError("Не удалось создать хранилище даже в памяти: \(error)")
            }
        }
    }
}
