import ComposableArchitecture
import Foundation
import SpacelyCore

/// Compression setup sheet.
///
/// Files come from the category list (the user's selection), from manual selection (`PhotosPicker`, by
/// `localIdentifier`) or, for the `compress/<category>` route, the category's largest recommended files (at most
/// `CompressionRules.maxBatchSize`). Defaults come from user settings; changes apply to this batch only.
@Reducer
public struct CompressionSetupFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// `nil` for manual selection.
        public var category: MediaCategory?
        /// Manual selection: which files to look up in the scanner.
        public var requestedIDs: [String]?
        /// `nil` until the scanner sends data.
        public var items: [MediaItem]?
        /// Manual selection: files not found in the library (e.g. with limited access).
        public var missingCount = 0
        public var settings: CompressionSettings
        public var saveMode: SaveMode
        public var showsAdvanced = false
        public var isStarting = false
        public var errorMessage: String?
        /// Opened from the list: on iPad its files follow the list's selection.
        public var followsBrowserSelection: Bool

        /// - Parameters:
        ///   - items: selected files; `nil` takes the recommended ones in `category` or `assetIDs`.
        ///   - assetIDs: manual selection (`PhotosPicker`).
        public init(category: MediaCategory? = nil, items: [MediaItem]? = nil, assetIDs: [String]? = nil) {
            @Shared(.userSettings)
            var userSettings
            self.category = category
            self.items = items
            self.requestedIDs = assetIDs
            self.settings = userSettings.compressionSettings
            self.saveMode = userSettings.saveMode
            self.followsBrowserSelection = category != nil && items != nil
        }

        /// Files the queue will take with the current settings.
        public var acceptedItems: [MediaItem] {
            (items ?? []).filter { $0.queueRestriction(settings: settings) == nil }
        }

        public var skipped: [(restriction: QueueRestriction, count: Int)] {
            let restrictions = (items ?? []).compactMap { $0.queueRestriction(settings: settings) }
            return QueueRestriction.allCases.compactMap { restriction in
                let count = restrictions.filter { $0 == restriction }.count
                return count > 0 ? (restriction, count) : nil
            }
        }

        /// `nil` for a mixed set.
        public var kind: MediaKind? {
            MediaPhrases.commonKind(of: acceptedItems.map(\.kind))
        }

        public var hasVideos: Bool { (items ?? []).contains { $0.kind == .video } }
        public var hasPhotos: Bool { (items ?? []).contains { $0.kind == .photo } }

        public var estimate: SavingsEstimate { estimate(with: settings) }

        /// Codec and toggles are kept.
        public func estimate(for preset: CompressionPreset) -> SavingsEstimate {
            var presetSettings = settings
            presetSettings.apply(preset)
            return estimate(with: presetSettings)
        }

        private func estimate(with settings: CompressionSettings) -> SavingsEstimate {
            let estimator = SavingsEstimator(settings: settings)
            return acceptedItems.reduce(SavingsEstimate(originalSize: 0, estimatedSize: 0)) { total, item in
                // A file that isn't compressible per the estimate is marked "Already optimal" by the queue and stays as
                // is.
                let estimate =
                    estimator.estimate(for: item)
                    ?? SavingsEstimate(originalSize: item.fileSize, estimatedSize: item.fileSize)
                return SavingsEstimate(
                    originalSize: total.originalSize + estimate.originalSize,
                    estimatedSize: total.estimatedSize + estimate.estimatedSize)
            }
        }

        public var hdrToSDRCount: Int {
            guard settings.video.codec == .h264 else { return 0 }
            return acceptedItems.filter { $0.kind == .video && $0.traits.contains(.hdr) }.count
        }

        public var rawCount: Int { acceptedItems.filter { $0.photoFormat == .raw }.count }

        public var editedCount: Int { acceptedItems.filter { $0.traits.contains(.edited) }.count }

        public var slowMotionCount: Int {
            acceptedItems.filter { $0.kind == .video && $0.traits.contains(.slowMotion) }.count
        }

        public var canStart: Bool { !acceptedItems.isEmpty && !isStarting }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        /// Fetches files from the scanner if none were passed.
        case task
        case itemsLoaded([MediaItem], missingCount: Int)
        /// iPad: the panel in the right column next to the list.
        case itemsChanged([MediaItem])
        case presetTapped(CompressionPreset)
        /// Restores the preset parameters from user settings.
        case resetAdvancedButtonTapped
        case advancedButtonTapped
        case cancelButtonTapped
        case startButtonTapped
        case startFailed(String)
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            case started
        }
    }

    @Dependency(\.dismiss)
    var dismiss
    @Dependency(\.libraryScanner)
    var libraryScanner
    @Dependency(\.compressionQueue)
    var compressionQueue

    public init() { }

    private enum CancelID {
        case items
    }

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .task:
                guard state.items == nil else { return .none }
                if let ids = state.requestedIDs {
                    return .run { [libraryScanner] send in
                        for await scan in libraryScanner.updates() {
                            let byID = Dictionary(
                                scan.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                            let found = ids.compactMap { byID[$0] }
                            // The file may still turn up until the scanner finishes.
                            guard found.count == ids.count || scan.phase == .upToDate else { continue }
                            await send(.itemsLoaded(found, missingCount: ids.count - found.count))
                        }
                    }
                    .cancellable(id: CancelID.items, cancelInFlight: true)
                }
                guard let category = state.category else {
                    state.items = []
                    return .none
                }
                @Shared(.userSettings)
                var userSettings
                let settings = userSettings
                return .run { [libraryScanner] send in
                    for await scan in libraryScanner.updates() {
                        let items = scan.items.defaultSelection(in: category, settings: settings)
                        await send(.itemsLoaded(Array(items.prefix(CompressionRules.maxBatchSize)), missingCount: 0))
                    }
                }
                .cancellable(id: CancelID.items, cancelInFlight: true)

            case .itemsLoaded(let items, let missingCount):
                state.items = items
                state.missingCount = missingCount
                return .none

            case .itemsChanged(let items):
                guard !state.isStarting else { return .none }
                state.items = items
                return .none

            case .presetTapped(let preset):
                state.settings.apply(preset)
                return .none

            case .resetAdvancedButtonTapped:
                @Shared(.userSettings)
                var userSettings
                let preset = state.settings.preset ?? userSettings.preset
                var settings = userSettings.compressionSettings
                settings.apply(preset)
                state.settings = settings
                return .none

            case .advancedButtonTapped:
                state.showsAdvanced = true
                return .none

            case .cancelButtonTapped:
                return .run { [dismiss] _ in await dismiss() }

            case .startButtonTapped:
                guard state.canStart else { return .none }
                state.isStarting = true
                state.errorMessage = nil
                let items = state.acceptedItems
                let settings = state.settings
                let saveMode = state.saveMode
                return .concatenate(
                    .cancel(id: CancelID.items),
                    .run { [compressionQueue] send in
                        do {
                            _ = try await compressionQueue.enqueue(items, settings, saveMode)
                            await send(.delegate(.started))
                        } catch CompressionQueueError.batchInProgress {
                            await send(
                                .startFailed(String(localized: "Сначала завершите текущее сжатие", bundle: .module)))
                        } catch CompressionQueueError.nothingToCompress {
                            await send(.startFailed(String(localized: "Эти файлы пока не сжимаются", bundle: .module)))
                        } catch CompressionQueueError.tooManyFiles {
                            await send(
                                .startFailed(
                                    String(
                                        localized:
                                            "За раз можно сжать не больше \(CompressionRules.maxBatchSize) файлов",
                                        bundle: .module)))
                        } catch {
                            await send(.startFailed(error.localizedDescription))
                        }
                    }
                )

            case .startFailed(let message):
                state.isStarting = false
                state.errorMessage = message
                return .none

            case .delegate:
                return .none
            }
        }
    }
}
