import ComposableArchitecture
import Foundation
import SpacelyCore

/// Сетка медиа категории: бейджи экономии, сортировка, фильтры, выбор.
///
/// Сначала ничего не выбрано — файлы выбирает пользователь, не больше `CompressionRules.maxBatchSize` за раз:
/// касание сверх лимита не выбирает файл и показывает подсказку. «Выбрать все» добирает выбор рекомендуемыми
/// файлами в порядке сортировки до лимита. Пропущенные файлы можно выбрать вручную; файлы, которые очередь
/// не берёт (`QueueRestriction`), выбрать нельзя. Число колонок сетки сохраняется в настройках пользователя.
@Reducer
public struct MediaBrowserFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public var category: MediaCategory
        /// Файлы категории в порядке сортировки; `nil` — сканер ещё не прислал данные.
        public var entries: IdentifiedArrayOf<Entry>?
        public var selection: Set<MediaItem.ID>
        /// Подсказка «не больше 10 файлов за раз»: пользователь коснулся файла, когда выбор заполнен.
        public var isLimitHintVisible = false
        /// Сколько раз касание упёрлось в лимит — вибрация и объявление VoiceOver на каждое.
        public var limitHitCount = 0
        public var sort: Sort = .savings
        public var filter: Filter = .all
        @Shared(.userSettings)
        public var settings
        /// Файлы последнего сканирования — для пересчёта при смене настроек.
        @ObservationStateIgnored
        public var items: [MediaItem] = []

        public init(category: MediaCategory, entries: [Entry]? = nil, selection: Set<MediaItem.ID> = []) {
            self.category = category
            self.entries = entries.map { IdentifiedArray(uniqueElements: $0) }
            self.selection = selection
        }

        /// Колонки сетки: меняются в меню списка (`columnsChanged`) и хранятся в настройках.
        public var columns: GridColumns { settings.browserColumns }

        /// Файлы с учётом фильтра.
        public var visibleEntries: [Entry] {
            guard let entries else { return [] }
            switch filter {
            case .all: return Array(entries)
            case .recommended: return entries.filter(\.isRecommended)
            case .skipped: return entries.filter { !$0.isRecommended }
            }
        }

        /// Из чего выбирает «Выбрать все»: рекомендуемые среди видимых, а если их нет (фильтр «Пропущенные») —
        /// все видимые, которые можно сжать.
        public var selectAllTargets: [Entry] {
            let visible = visibleEntries
            let recommended = visible.filter(\.isRecommended)
            return recommended.isEmpty ? visible.filter(\.isSelectable) : recommended
        }

        /// Выбрано столько, сколько можно сжать за раз.
        public var isSelectionFull: Bool { selection.count >= CompressionRules.maxBatchSize }

        /// Что сделает кнопка «Выбрать все» / «Выбрать 10» / «Снять выбор».
        public var selectAllAction: SelectAllAction {
            let unselected = selectAllTargets.map(\.id).filter { !selection.contains($0) }
            let free = CompressionRules.maxBatchSize - selection.count
            guard !unselected.isEmpty, free > 0 else { return selection.isEmpty ? .unavailable : .deselect }
            return .select(Array(unselected.prefix(free)), isAll: unselected.count <= free)
        }

        /// Выбранные файлы в порядке сортировки.
        public var selectedItems: [MediaItem] {
            (entries ?? []).filter { selection.contains($0.id) }.map(\.item)
        }

        /// «≈ X освободится» для выбранных файлов.
        public var selectedEstimate: SavingsEstimate {
            (entries ?? []).reduce(SavingsEstimate(originalSize: 0, estimatedSize: 0)) { total, entry in
                guard selection.contains(entry.id), let estimate = entry.estimate else { return total }
                return SavingsEstimate(
                    originalSize: total.originalSize + estimate.originalSize,
                    estimatedSize: total.estimatedSize + estimate.estimatedSize)
            }
        }

        /// «≈ X можно освободить» в категории — сумма по рекомендуемым файлам.
        public var recommendedSavings: Int64 {
            (entries ?? []).reduce(0) { $0 + ($1.isRecommended ? ($1.estimate?.savedBytes ?? 0) : 0) }
        }
    }

    /// Файл в сетке: метаданные, прогноз и почему он не выбран по умолчанию.
    public struct Entry: Identifiable, Equatable, Sendable {
        public var item: MediaItem
        /// `nil` — файл не сжимается.
        public var estimate: SavingsEstimate?
        /// Действующие причины исключения (с учётом настроек).
        public var reasons: Set<ExclusionReason>
        /// Очередь не берёт файл (GIF).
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

        /// Можно выбрать: очередь сожмёт файл.
        public var isSelectable: Bool { estimate != nil && restriction == nil }

        /// Рекомендуется — фильтр «Рекомендуемые», «Выбрать все», «Можно освободить» и `defaultSelection`.
        public var isRecommended: Bool { isSelectable && reasons.isEmpty }

        /// Причина для бейджа: самая содержательная («Уже сжато» важнее «Не стоит сжимать»).
        public var primaryReason: ExclusionReason? {
            Self.reasonPriority.first { reasons.contains($0) }
        }

        static let reasonPriority: [ExclusionReason] = [
            .alreadyCompressed, .sharedAlbum, .slowMotion, .cinematic, .spatial, .lowSavings,
        ]
    }

    public enum SelectAllAction: Equatable, Sendable {
        /// Добавить файлы к выбору в порядке сортировки; `isAll` — поместились все («Выбрать все»),
        /// иначе — только до лимита («Выбрать 10»).
        case select([MediaItem.ID], isAll: Bool)
        /// Выбор заполнен или выбраны все — «Снять выбор» снимает его целиком.
        case deselect
        /// Выбирать нечего.
        case unavailable
    }

    public enum Sort: String, CaseIterable, Hashable, Sendable {
        /// По ожидаемой экономии — по умолчанию.
        case savings
        case size
        /// Сначала новые.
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
        /// Без действующих исключений.
        case recommended
        /// С исключениями: «Не стоит сжимать», замедленные, уже сжатые и т. п.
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
        /// Экран появился: подписаться на сканер и настройки.
        case task
        case scanUpdated([MediaItem])
        /// Настройки пользователя изменились (значение — из уведомления: `@Shared` сообщает о нём до записи).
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
            /// Сжать выбранные файлы.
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

    /// Сколько показывается подсказка о лимите.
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
                        // Колонки сетки на прогнозы не влияют — их смена ничего не пересчитывает.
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
                // Удалённые из галереи и ставшие несжимаемыми (смена настроек) из выбора уходят.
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

    /// Прогнозы считаются вне главного потока: в категории могут быть тысячи файлов.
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
                // Несжимаемые — в конце; при равной экономии — крупные первыми.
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
