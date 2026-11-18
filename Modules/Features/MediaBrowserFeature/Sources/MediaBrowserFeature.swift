import ComposableArchitecture
import Foundation
import SpacelyCore

/// Category media grid with savings badges, sorting, filters and selection.
///
/// Nothing is selected initially: the user picks files, at most `CompressionRules.maxBatchSize` at a time; a tap over
/// the limit doesn't select and shows a hint. "Select all" fills the selection with recommended files in sort order up
/// to the limit. Skipped files can be selected manually; files the queue doesn't take (`QueueRestriction`) can't.
@Reducer
public struct MediaBrowserFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public var category: MediaCategory
        /// In sort order; `nil` until the scanner sends data.
        public var entries: IdentifiedArrayOf<Entry>?
        public var selection: Set<MediaItem.ID>
        /// The user tapped a file while the selection was full.
        public var isLimitHintVisible = false
        /// Each hit triggers haptics and a VoiceOver announcement.
        public var limitHitCount = 0
        public var sort: Sort = .savings
        public var filter: Filter = .all
        @Shared(.userSettings)
        public var settings
        /// For recomputing when settings change.
        @ObservationStateIgnored
        public var items: [MediaItem] = []

        public init(category: MediaCategory, entries: [Entry]? = nil, selection: Set<MediaItem.ID> = []) {
            self.category = category
            self.entries = entries.map { IdentifiedArray(uniqueElements: $0) }
            self.selection = selection
        }

        public var columns: GridColumns { settings.browserColumns }

        public var visibleEntries: [Entry] {
            guard let entries else { return [] }
            switch filter {
            case .all: return Array(entries)
            case .recommended: return entries.filter(\.isRecommended)
            case .skipped: return entries.filter { !$0.isRecommended }
            }
        }

        /// Recommended among the visible ones, or, if there are none (the "Skipped" filter), all visible compressible
        /// ones.
        public var selectAllTargets: [Entry] {
            let visible = visibleEntries
            let recommended = visible.filter(\.isRecommended)
            return recommended.isEmpty ? visible.filter(\.isSelectable) : recommended
        }

        public var isSelectionFull: Bool { selection.count >= CompressionRules.maxBatchSize }

        public var selectAllAction: SelectAllAction {
            let unselected = selectAllTargets.map(\.id).filter { !selection.contains($0) }
            let free = CompressionRules.maxBatchSize - selection.count
            guard !unselected.isEmpty, free > 0 else { return selection.isEmpty ? .unavailable : .deselect }
            return .select(Array(unselected.prefix(free)), isAll: unselected.count <= free)
        }

        /// In sort order.
        public var selectedItems: [MediaItem] {
            (entries ?? []).filter { selection.contains($0.id) }.map(\.item)
        }

        public var selectedEstimate: SavingsEstimate {
            (entries ?? []).reduce(SavingsEstimate(originalSize: 0, estimatedSize: 0)) { total, entry in
                guard selection.contains(entry.id), let estimate = entry.estimate else { return total }
                return SavingsEstimate(
                    originalSize: total.originalSize + estimate.originalSize,
                    estimatedSize: total.estimatedSize + estimate.estimatedSize)
            }
        }

        /// Sum over recommended files.
        public var recommendedSavings: Int64 {
            (entries ?? []).reduce(0) { $0 + ($1.isRecommended ? ($1.estimate?.savedBytes ?? 0) : 0) }
        }
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public var item: MediaItem
        /// `nil` if the file isn't compressible.
        public var estimate: SavingsEstimate?
        /// Active ones, respecting settings.
        public var reasons: Set<ExclusionReason>
        public var restriction: QueueRestriction?

        public init(
            item: MediaItem, estimate: SavingsEstimate?, reasons: Set<ExclusionReason> = [],
            restriction: QueueRestriction? = nil
        ) {
            self.item = item
            self.estimate = estimate
            self.reasons = reasons
            self.restriction = restriction
        }

        public var id: MediaItem.ID { item.id }

        public var isSelectable: Bool { estimate != nil && restriction == nil }

        /// Used by the "Recommended" filter, "Select all", the overview total and `defaultSelection`.
        public var isRecommended: Bool { isSelectable && reasons.isEmpty }

        /// The most informative one ("Already compressed" beats "Not worth compressing").
        public var primaryReason: ExclusionReason? {
            Self.reasonPriority.first { reasons.contains($0) }
        }

        static let reasonPriority: [ExclusionReason] = [
            .alreadyCompressed, .sharedAlbum, .slowMotion, .cinematic, .spatial, .lowSavings,
        ]
    }

    public enum SelectAllAction: Equatable, Sendable {
        /// `isAll` means everything fit ("Select all"), otherwise only up to the limit ("Select 10").
        case select([MediaItem.ID], isAll: Bool)
        case deselect
        case unavailable
    }

    public enum Sort: String, CaseIterable, Hashable, Sendable {
        /// Default.
        case savings
        case size
        /// Newest first.
        case date

        public var title: LocalizedStringResource {
            switch self {
            case .savings: LocalizedStringResource("По экономии", bundle: .module)
            case .size: LocalizedStringResource("По размеру", bundle: .module)
            case .date: LocalizedStringResource("По дате", bundle: .module)
            }
        }
    }

    public enum Filter: String, CaseIterable, Hashable, Sendable {
        case all
        case recommended
        case skipped

        public var title: LocalizedStringResource {
            switch self {
            case .all: LocalizedStringResource("Все", bundle: .module)
            case .recommended: LocalizedStringResource("Рекомендуемые", bundle: .module)
            case .skipped: LocalizedStringResource("Пропущенные", bundle: .module)
            }
        }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        case task
        case scanUpdated([MediaItem])
        /// The value comes from the notification: `@Shared` publishes before writing.
        case settingsChanged(UserSettings)
        case entriesComputed([Entry])
        case itemTapped(id: MediaItem.ID)
        case limitHintExpired
        case selectAllButtonTapped
        case columnsChanged(GridColumns)
        case compressButtonTapped
        case compareMenuTapped(id: MediaItem.ID)
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            case compress(MediaCategory, items: [MediaItem])
            case compare(itemID: String)
        }
    }

    @Dependency(\.libraryScanner)
    var libraryScanner
    @Dependency(\.continuousClock)
    var clock

    public init() { }

    private enum CancelID {
        case scan
        case settings
        case entries
        case limitHint
    }

    static let limitHintDuration: Duration = .seconds(3)

    public var body: some ReducerOf<Self> {
        BindingReducer()
            .onChange(of: \.sort) { _, sort in
                Reduce { state, _ in
                    if let entries = state.entries {
                        state.entries = IdentifiedArray(uniqueElements: Self.sorted(Array(entries), by: sort))
                    }
                    return .none
                }
            }
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .task:
                let settings = state.$settings
                return .merge(
                    .run { [libraryScanner] send in
                        for await scan in libraryScanner.updates() {
                            await send(.scanUpdated(scan.items))
                        }
                    }
                    .cancellable(id: CancelID.scan, cancelInFlight: true),
                    .publisher {
                        // Grid columns don't affect estimates, so changing them recomputes nothing.
                        settings.publisher.removeDuplicates { $0.ignoringLayout == $1.ignoringLayout }.dropFirst()
                            .map { Action.settingsChanged($0) }
                    }
                    .cancellable(id: CancelID.settings, cancelInFlight: true)
                )

            case .scanUpdated(let items):
                state.items = items
                return computeEntries(state, settings: state.settings)

            case .settingsChanged(let settings):
                return computeEntries(state, settings: settings)

            case .entriesComputed(let entries):
                state.entries = IdentifiedArray(uniqueElements: entries)
                // Files deleted from the library or no longer compressible (settings changed) leave the selection.
                state.selection.formIntersection(entries.filter(\.isSelectable).map(\.id))
                return .none

            case .itemTapped(let id):
                guard state.entries?[id: id]?.isSelectable == true else { return .none }
                if state.selection.remove(id) != nil {
                    return .none
                }
                guard !state.isSelectionFull else {
                    state.isLimitHintVisible = true
                    state.limitHitCount += 1
                    return .run { [clock] send in
                        try await clock.sleep(for: Self.limitHintDuration)
                        await send(.limitHintExpired)
                    }
                    .cancellable(id: CancelID.limitHint, cancelInFlight: true)
                }
                state.selection.insert(id)
                return .none

            case .limitHintExpired:
                state.isLimitHintVisible = false
                return .none

            case .selectAllButtonTapped:
                switch state.selectAllAction {
                case .select(let ids, _):
                    state.selection.formUnion(ids)
                case .deselect:
                    state.selection.removeAll()
                case .unavailable:
                    break
                }
                return .none

            case .columnsChanged(let columns):
                state.$settings.withLock { $0.browserColumns = columns }
                return .none

            case .compressButtonTapped:
                let items = state.selectedItems
                guard !items.isEmpty else { return .none }
                return .send(.delegate(.compress(state.category, items: items)))

            case .compareMenuTapped(let id):
                return .send(.delegate(.compare(itemID: id)))

            case .delegate:
                return .none
            }
        }
    }

    /// Off the main thread: a category may have thousands of files.
    private func computeEntries(_ state: State, settings: UserSettings) -> Effect<Action> {
        let items = state.items
        let category = state.category
        let sort = state.sort
        return .run { send in
            let entries = Self.entries(from: items, category: category, settings: settings)
            await send(.entriesComputed(Self.sorted(entries, by: sort)))
        }
        .cancellable(id: CancelID.entries, cancelInFlight: true)
    }

    static func entries(from items: [MediaItem], category: MediaCategory, settings: UserSettings) -> [Entry] {
        let estimator = settings.estimator
        let compression = settings.compressionSettings
        let active = settings.exclusions.activeReasons
        return items.filter { $0.belongs(to: category) }.map { item in
            let estimate = estimator.estimate(for: item)
            let reasons = estimate.map { ExclusionReason.reasons(for: item, estimate: $0).intersection(active) } ?? []
            return Entry(
                item: item, estimate: estimate, reasons: reasons,
                restriction: item.queueRestriction(settings: compression))
        }
    }

    static func sorted(_ entries: [Entry], by sort: Sort) -> [Entry] {
        entries.sorted { lhs, rhs in
            switch sort {
            case .savings:
                // Incompressible ones last; on equal savings, larger files first.
                let left = lhs.isSelectable ? (lhs.estimate?.savedBytes ?? 0) : -1
                let right = rhs.isSelectable ? (rhs.estimate?.savedBytes ?? 0) : -1
                if left != right { return left > right }
                return lhs.item.fileSize > rhs.item.fileSize
            case .size:
                if lhs.item.fileSize != rhs.item.fileSize { return lhs.item.fileSize > rhs.item.fileSize }
                return lhs.id < rhs.id
            case .date:
                let left = lhs.item.creationDate ?? .distantPast
                let right = rhs.item.creationDate ?? .distantPast
                if left != right { return left > right }
                return lhs.id < rhs.id
            }
        }
    }
}
