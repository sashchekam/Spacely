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
import os

/// Composition root: live implementations from the Core modules are plugged into the dependency clients declared in
/// SpacelyCore.
enum AppDependencies {
    static func prepare(_ options: LaunchOptions) {
        prepareDependencies { values in
            #if DEBUG
                if options.useMocks {
                    values.context = .preview
                    // Except the widget: mock totals go to the simulator's Home Screen, which makes them easy to check.
                    // A regular launch overwrites the snapshot. The language and the build are real too: they belong to
                    // the process.
                    values.widgetSnapshot = .live()
                    values.language = .live
                    values.buildInfo = .live
                    if let access = options.mockAccess {
                        // Like the system: once the onboarding prompt is answered, access becomes full.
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
            // A single history instance: the queue writes to it, and the scanner marks results as already compressed on
            // its changes.
            let history = HistoryStore(modelContainer: modelContainer)
            values.photoLibrary = .live()
            values.thumbnails = .live()
            values.deviceStorage = .live
            values.widgetSnapshot = .live()
            values.language = .live
            values.buildInfo = .live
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
                // Info.plist allows `<bundle id>.compression.*` (BGTaskSchedulerPermittedIdentifiers).
                activity: SystemQueueActivity(identifierPrefix: "\(bundleID).compression")
            )
        )
    }

    /// The only SwiftData container in the process (see `ModelContainer.spacely`).
    ///
    /// If the on-disk store can't be opened, the app falls back to an in-memory store: the scanner cache is rebuilt,
    /// but the queue and history aren't persisted until the next launch.
    private static func makeModelContainer() -> ModelContainer {
        do {
            return try ModelContainer.spacely()
        } catch {
            Logger.storage.fault("Store unavailable, falling back to memory: \(error.logSummary, privacy: .public)")
            do {
                return try ModelContainer.spacely(inMemory: true)
            } catch {
                fatalError("Can't create even an in-memory store: \(error)")
            }
        }
    }
}
