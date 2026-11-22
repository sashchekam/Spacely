import ComposableArchitecture
import CompressionQueue
import FirebaseServices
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
                    // No Firebase, so screenshots don't depend on the server; launch overrides still apply.
                    values.remoteConfig = .inMemory(RemoteConfigSnapshot(overrides: options.remoteConfigOverrides))
                    values.analytics = .inMemory()
                    if let scenario = options.mockScenario {
                        apply(scenario, to: &values)
                    }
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
            values.remoteConfig = .live(store: makeRemoteConfigStore(options))
            values.analytics = .live(reporter: makeAnalyticsReporter(options))
            values.compressionHistory = .live(history: history)
            values.libraryScanner = .live(modelContainer: modelContainer, history: history)
            values.compressionQueue = .live(
                queue: makeCompressionQueue(
                    modelContainer: modelContainer, history: history, analytics: values.analytics))
            values.comparison = .live(
                renderer: ComparisonRenderer(
                    loader: PhotoKitOriginalLoader(), photoCompressor: PhotoCompressor(),
                    videoCompressor: VideoCompressor()))
        }
    }

    #if DEBUG
        private static func apply(_ scenario: LaunchOptions.MockScenario, to values: inout DependencyValues) {
            switch scenario {
            case .emptyLibrary:
                values.libraryScanner = scanner(LibraryScan(phase: .upToDate, items: []))
            case .scanning:
                let items = MediaItem.previewLibrary
                let processed = items.count / 2
                values.libraryScanner = scanner(
                    LibraryScan(
                        phase: .scanning(processed: processed, total: items.count),
                        items: Array(items.prefix(processed))
                    ))
            case .interruptedQueue:
                let jobs = MediaItem.previewLibrary.prefix(3).enumerated().map { index, item in
                    CompressionJob(
                        id: UUID(), assetID: item.id, kind: item.kind,
                        status: index == 0 ? .completed : .pending, originalSize: item.fileSize,
                        resultSize: index == 0 ? item.fileSize / 4 : nil,
                        resultAssetID: index == 0 ? "\(item.id)-compressed" : nil
                    )
                }
                let batch = CompressionBatch(
                    id: UUID(), createdAt: .now, settings: CompressionSettings(), saveMode: .copy, jobs: jobs)
                values.compressionQueue = .preview(interruptedBatch: batch)
            }
        }

        private static func scanner(_ scan: LibraryScan) -> LibraryScannerClient {
            LibraryScannerClient(
                updates: {
                    AsyncStream { continuation in
                        continuation.yield(scan)
                        continuation.finish()
                    }
                },
                rescan: { }
            )
        }
    #endif

    private static func makeCompressionQueue(
        modelContainer: ModelContainer, history: HistoryStore, analytics: AnalyticsClient
    ) -> CompressionQueue {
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
            ),
            analytics: analytics
        )
    }

    /// Called from `SpacelyApp.init`, before launching finishes: Firebase logs an error if it isn't configured by then,
    /// and the dependencies are prepared later, with the first frame. Mocks and the test host don't use Firebase.
    static func configureFirebase(_ options: LaunchOptions) {
        guard !options.useMocks, !options.isTestHost else { return }
        FirebaseSetup.configure()
    }

    /// A Debug build sends only with `-SpacelyAnalytics YES`, so development doesn't mix into the App Store data (one
    /// Firebase project for both).
    private static func makeAnalyticsReporter(_ options: LaunchOptions) -> AnalyticsReporter {
        #if DEBUG
            let isAllowed = options.sendsAnalytics
        #else
            let isAllowed = true
        #endif
        let sink = FirebaseAnalyticsSink()
        if sink == nil {
            Logger.analytics.notice("No GoogleService-Info.plist: analytics only fills the journal")
        }
        return AnalyticsReporter(sink: sink, isAllowed: isAllowed)
    }

    /// Overrides (debug menu, `-SpacelyRemoteConfig`) only in Debug: an App Store build always uses Firebase values.
    private static func makeRemoteConfigStore(_ options: LaunchOptions) -> RemoteConfigStore {
        #if DEBUG
            let allowsOverrides = true
            // Every launch and return from the background fetches, so a change in the console shows up at once.
            let minimumFetchInterval: TimeInterval = 0
        #else
            let allowsOverrides = false
            let minimumFetchInterval: TimeInterval = 12 * 60 * 60
        #endif
        let fetcher = FirebaseRemoteConfigFetcher(minimumFetchInterval: minimumFetchInterval)
        if fetcher == nil {
            Logger.remoteConfig.notice("No GoogleService-Info.plist: remote config uses the defaults")
        }
        return RemoteConfigStore(
            fetcher: fetcher,
            directory: .applicationSupportDirectory.appending(component: "RemoteConfig"),
            allowsOverrides: allowsOverrides,
            launchOverrides: options.remoteConfigOverrides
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
