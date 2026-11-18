import ComposableArchitecture
import CompressionQueue
import Foundation
import LibraryScanner
import LibraryWriter
import Persistence
import PhotoCompressor
import PhotoLibrary
import SpacelyCore
import SwiftData
import VideoCompressor
import WidgetData

/// Composition root: здесь живые реализации из Core-модулей подставляются в клиенты зависимостей,
/// объявленные в SpacelyCore. Фичи видят только интерфейсы.
enum AppDependencies {
    static func prepare(_ options: LaunchOptions) {
        prepareDependencies { values in
            #if DEBUG
                if options.useMocks {
                    // Все клиенты отдают previewValue — фейковые данные без доступа к галерее.
                    values.context = .preview
                    // Кроме виджетов: суммы моков попадают на домашний экран симулятора — так их проще проверять
                    // (`scripts/sim.sh run --mock [--access …]`). Обычный запуск перезапишет снимок.
                    values.widgetSnapshot = .live()
                    if let access = options.mockAccess {
                        // Как в системе: после ответа в онбординге статус становится полным.
                        let current = LockIsolated(access)
                        values.photoLibrary.authorizationStatus = { current.value }
                        values.photoLibrary.requestAuthorization = {
                            current.withValue { if $0 == .notDetermined { $0 = .full } }
                            return current.value
                        }
                    }
                    return
                }
            #endif
            let modelContainer = makeModelContainer()
            // Один экземпляр истории: очередь пишет в неё, сканер по её сигналу помечает результаты «Уже сжато».
            let history = HistoryStore(modelContainer: modelContainer)
            values.photoLibrary = .live()
            values.thumbnails = .live()
            values.deviceStorage = .live
            values.widgetSnapshot = .live()
            values.compressionHistory = .live(history: history)
            values.libraryScanner = .live(modelContainer: modelContainer, history: history)
            values.compressionQueue = .live(
                queue: makeCompressionQueue(modelContainer: modelContainer, history: history))
            values.comparison = .live(
                renderer: ComparisonRenderer(
                    loader: PhotoKitOriginalLoader(), photoCompressor: PhotoCompressor(),
                    videoCompressor: VideoCompressor()))
        }
    }

    private static func makeCompressionQueue(modelContainer: ModelContainer, history: HistoryStore) -> CompressionQueue
    {
        let bundleID = Bundle.main.bundleIdentifier ?? "app.spacely.Spacely"
        return CompressionQueue(
            modelContainer: modelContainer,
            history: history,
            services: CompressionQueue.Services(
                photoCompressor: PhotoCompressor(),
                videoCompressor: VideoCompressor(),
                loader: PhotoKitOriginalLoader(),
                writer: PhotoKitLibraryWriter(),
                // Info.plist разрешает `<bundle id>.compression.*` (BGTaskSchedulerPermittedIdentifiers).
                activity: SystemQueueActivity(identifierPrefix: "\(bundleID).compression")
            )
        )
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
