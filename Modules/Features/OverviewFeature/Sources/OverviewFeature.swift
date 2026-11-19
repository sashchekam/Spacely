import ComposableArchitecture
import Foundation
import SpacelyCore

/// Storage, the total that can be freed, category cards and manual selection.
///
/// The root screen on iPhone, the sidebar on iPad. Also owns library access: without an answer it asks `AppFeature` to
/// show onboarding, with limited access it shows a banner, on denial the "Open Settings" placeholder.
@Reducer
public struct OverviewFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Set by `AppFeature` for the iPad sidebar highlight.
        public var selection: Selection?
        /// `nil` until checked.
        public var access: LibraryAccess?
        /// `nil` until there's data.
        public var scanPhase: LibraryScan.Phase?
        /// `nil` until there's data.
        public var summary: LibrarySummary?
        /// `nil` until read.
        public var storage: DeviceStorage?
        /// `nil` when the queue is empty.
        public var queue: QueueSummary?
        public var isPickerPresented = false
        /// For recomputing totals when settings change.
        @ObservationStateIgnored
        public var items: [MediaItem] = []
        @Shared(.userSettings)
        public var settings

        public init(
            selection: Selection? = nil,
            access: LibraryAccess? = nil,
            scanPhase: LibraryScan.Phase? = nil,
            summary: LibrarySummary? = nil,
            storage: DeviceStorage? = nil,
            queue: QueueSummary? = nil
        ) {
            self.selection = selection
            self.access = access
            self.scanPhase = scanPhase
            self.summary = summary
            self.storage = storage
            self.queue = queue
        }

        /// "Large videos" get their own card only if there are any.
        public static let mainCategories: [MediaCategory] = [.videos, .raw, .screenshots, .photos]

        /// Access is granted but there are no totals yet: the scanner is reading the cache or scanning from scratch
        /// (first launch, rescan after an access change). Totals and categories appear at once when the scanner
        /// finishes instead of growing on screen.
        public var isAnalyzingLibrary: Bool {
            access?.canRead == true && summary == nil
        }

        /// `items` are incomplete during a full scan, so it's too early to compute totals.
        var isScanningWithoutSummary: Bool {
            guard summary == nil else { return false }
            switch scanPhase {
            case nil, .scanning: return true
            case .updating, .upToDate: return false
            }
        }
    }

    /// Without the job list, so the overview doesn't re-render on every percent.
    public struct QueueSummary: Equatable, Sendable {
        public var status: CompressionQueueState.Status
        public var finishedCount: Int
        public var totalCount: Int
        /// Rounded to a percent.
        public var fractionCompleted: Double

        public init(
            status: CompressionQueueState.Status, finishedCount: Int, totalCount: Int, fractionCompleted: Double = 0
        ) {
            self.status = status
            self.finishedCount = finishedCount
            self.totalCount = totalCount
            self.fractionCompleted = fractionCompleted
        }

        init?(_ state: CompressionQueueState) {
            guard let batch = state.batch else { return nil }
            self.init(
                status: state.status,
                finishedCount: batch.finishedCount,
                totalCount: batch.jobs.count,
                fractionCompleted: (state.fractionCompleted * 100).rounded(.down) / 100
            )
        }
    }

    public enum Selection: Hashable, Sendable {
        case category(MediaCategory)
        case settings
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        case task
        /// Access may have been changed in Settings.
        case sceneBecameActive
        case scanUpdated(LibraryScan)
        /// The value comes from the notification: `@Shared` publishes before writing.
        case settingsChanged(UserSettings)
        case summaryComputed(LibrarySummary)
        case storageLoaded(DeviceStorage)
        case queueUpdated(QueueSummary?)
        case resumeCompressionButtonTapped
        case compressionRowTapped
        case categoryTapped(MediaCategory)
        case pickManuallyButtonTapped
        case manualSelectionPicked([String])
        case settingsButtonTapped
        case openSystemSettingsButtonTapped
        case selectMorePhotosButtonTapped
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            case accessRequired
            case openCategory(MediaCategory)
            case compress(assetIDs: [String])
            case openSettings
            case openCompressionRun
        }
    }

    @Dependency(\.photoLibrary)
    var photoLibrary
    @Dependency(\.libraryScanner)
    var libraryScanner
    @Dependency(\.compressionQueue)
    var compressionQueue
    @Dependency(\.deviceStorage)
    var deviceStorage
    @Dependency(\.openURL)
    var openURL
    @Dependency(\.widgetSnapshot)
    var widgetSnapshot

    public init() { }

    private enum CancelID {
        case scan
        case queue
        case settings
        case summary
        case widget
    }

    /// `UIApplication.openSettingsURLString`.
    static let systemSettingsURL = URL(string: "app-settings:")!

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .task:
                let access = photoLibrary.authorizationStatus()
                state.access = access
                if !access.canRead {
                    // A picker opened by a launch link is useless without library access.
                    state.isPickerPresented = false
                }
                var effects: [Effect<Action>] = [loadStorage()]
                if access == .notDetermined {
                    effects.append(.send(.delegate(.accessRequired)))
                }
                if access.canRead {
                    effects.append(observeLibrary(state))
                } else {
                    // No totals without access: the widget offers to open the app.
                    effects.append(updateWidget(WidgetSnapshot(access: access)))
                }
                return .merge(effects)

            case .sceneBecameActive:
                let previous = state.access
                let access = photoLibrary.authorizationStatus()
                state.access = access
                if !access.canRead {
                    state.isPickerPresented = false
                }
                var effects: [Effect<Action>] = [loadStorage()]
                if access != previous, access.canRead {
                    if previous?.canRead == true {
                        // Limited ↔ full: the scanner cache was built from a different set of files.
                        effects.append(.run { [libraryScanner] _ in await libraryScanner.rescan() })
                    } else {
                        effects.append(observeLibrary(state))
                    }
                }
                if access != previous, !access.canRead {
                    effects.append(updateWidget(WidgetSnapshot(access: access)))
                }
                return .merge(effects)

            case .scanUpdated(let scan):
                state.scanPhase = scan.phase
                state.items = scan.items
                if case .scanning = scan.phase, state.summary == nil || scan.items.isEmpty {
                    // A full scan without totals (including after an empty cache reset on an access change): the
                    // overview shows the library analysis until the end, not totals growing with each batch.
                    state.summary = nil
                    return .cancel(id: CancelID.summary)
                }
                return computeSummary(items: scan.items, settings: state.settings)

            case .settingsChanged(let settings):
                // Totals aren't computed during the analysis: the end of the scan computes them with the new settings.
                guard !state.isScanningWithoutSummary else { return .none }
                return computeSummary(items: state.items, settings: settings)

            case .summaryComputed(let summary):
                state.summary = summary
                // The widget sees what the overview sees: the total is computed only from complete scanner data.
                guard let access = state.access else { return .none }
                return updateWidget(WidgetSnapshot(access: access, summary: summary))

            case .storageLoaded(let storage):
                state.storage = storage
                return .none

            case .queueUpdated(let queue):
                state.queue = queue
                return .none

            case .resumeCompressionButtonTapped:
                return .merge(
                    .run { [compressionQueue] _ in await compressionQueue.resume() },
                    .send(.delegate(.openCompressionRun))
                )

            case .compressionRowTapped:
                return .send(.delegate(.openCompressionRun))

            case .categoryTapped(let category):
                return .send(.delegate(.openCategory(category)))

            case .pickManuallyButtonTapped:
                state.isPickerPresented = true
                return .none

            case .manualSelectionPicked(let ids):
                state.isPickerPresented = false
                guard !ids.isEmpty else { return .none }
                return .send(.delegate(.compress(assetIDs: ids)))

            case .settingsButtonTapped:
                return .send(.delegate(.openSettings))

            case .openSystemSettingsButtonTapped:
                return .run { [openURL] _ in await openURL(Self.systemSettingsURL) }

            case .selectMorePhotosButtonTapped:
                return .run { [photoLibrary] _ in await photoLibrary.presentLimitedLibraryPicker() }

            case .delegate:
                return .none
            }
        }
    }

    private func loadStorage() -> Effect<Action> {
        .run { [deviceStorage] send in
            if let storage = try? await deviceStorage.current() {
                await send(.storageLoaded(storage))
            }
        }
    }

    /// The stream doesn't finish while the screen is shown.
    private func observeLibrary(_ state: State) -> Effect<Action> {
        let settings = state.$settings
        return .merge(
            .run { [libraryScanner] send in
                for await scan in libraryScanner.updates() {
                    await send(.scanUpdated(scan))
                }
            }
            .cancellable(id: CancelID.scan, cancelInFlight: true),
            .run { [compressionQueue] send in
                var last: QueueSummary??
                for await queue in compressionQueue.updates() {
                    let summary = QueueSummary(queue)
                    guard summary != last else { continue }
                    last = summary
                    await send(.queueUpdated(summary))
                }
            }
            .cancellable(id: CancelID.queue, cancelInFlight: true),
            .publisher {
                // Grid columns and analytics consent don't affect totals, so changing them recomputes nothing.
                settings.publisher.removeDuplicates { $0.forEstimates == $1.forEstimates }.dropFirst()
                    .map { Action.settingsChanged($0) }
            }
            .cancellable(id: CancelID.settings, cancelInFlight: true)
        )
    }

    /// A new snapshot cancels a previous one that hasn't been written yet.
    private func updateWidget(_ snapshot: WidgetSnapshot) -> Effect<Action> {
        .run { [widgetSnapshot] _ in await widgetSnapshot.update(snapshot) }
            .cancellable(id: CancelID.widget, cancelInFlight: true)
    }

    /// Off the main thread: a large library means tens of thousands of estimates.
    private func computeSummary(items: [MediaItem], settings: UserSettings) -> Effect<Action> {
        .run { send in
            await send(.summaryComputed(LibrarySummary(items: items, settings: settings)))
        }
        .cancellable(id: CancelID.summary, cancelInFlight: true)
    }
}
