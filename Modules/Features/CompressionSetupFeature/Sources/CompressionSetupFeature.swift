import ComposableArchitecture
import Foundation
import SpacelyCore

/// Шторка настроек сжатия: пресеты, «Дополнительно», «Заменить / Копия», прогноз.
///
/// Файлы приходят из списка категории (выбор пользователя), из ручного выбора (`PhotosPicker`, по
/// `localIdentifier`) или — для маршрута `compress/<категория>` — самые крупные рекомендуемые файлы категории
/// (не больше `CompressionRules.maxBatchSize`).
/// Настройки по умолчанию — из настроек пользователя; изменения действуют только на эту пачку.
@Reducer
public struct CompressionSetupFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Категория, из которой открыта шторка; `nil` — ручной выбор.
        public var category: MediaCategory?
        /// Ручной выбор: какие файлы найти у сканера.
        public var requestedIDs: [String]?
        /// Что выбрано; `nil` — сканер ещё не прислал данные.
        public var items: [MediaItem]?
        /// Ручной выбор: сколько файлов не нашлось в галерее (например, при ограниченном доступе).
        public var missingCount = 0
        public var settings: CompressionSettings
        public var saveMode: SaveMode
        /// Открыт экран «Дополнительно».
        public var showsAdvanced = false
        /// Файлы ставятся в очередь.
        public var isStarting = false
        /// Очередь не приняла пачку.
        public var errorMessage: String?
        /// Шторка открыта из списка: на iPad её файлы следуют за выбором в списке.
        public var followsBrowserSelection: Bool

        /// - Parameters:
        ///   - category: категория списка, из которого открыта шторка.
        ///   - items: выбранные файлы; `nil` — рекомендуемые в `category` или `assetIDs`.
        ///   - assetIDs: ручной выбор (`PhotosPicker`).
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

        /// Файлы, которые очередь возьмёт с текущими настройками.
        public var acceptedItems: [MediaItem] {
            (items ?? []).filter { $0.queueRestriction(settings: settings) == nil }
        }

        /// Пропускаемые файлы по причинам (GIF).
        public var skipped: [(restriction: QueueRestriction, count: Int)] {
            let restrictions = (items ?? []).compactMap { $0.queueRestriction(settings: settings) }
            return QueueRestriction.allCases.compactMap { restriction in
                let count = restrictions.filter { $0 == restriction }.count
                return count > 0 ? (restriction, count) : nil
            }
        }

        /// Общий тип выбранных файлов для подписей «Сжать 12 видео»; `nil` — смешанный набор.
        public var kind: MediaKind? {
            MediaPhrases.commonKind(of: acceptedItems.map(\.kind))
        }

        public var hasVideos: Bool { (items ?? []).contains { $0.kind == .video } }
        public var hasPhotos: Bool { (items ?? []).contains { $0.kind == .photo } }

        /// Прогноз «7,5 ГБ → ≈ 1,2 ГБ» для текущих настроек.
        public var estimate: SavingsEstimate { estimate(with: settings) }

        /// Прогноз, если выбрать пресет (кодек и переключатели сохраняются).
        public func estimate(for preset: CompressionPreset) -> SavingsEstimate {
            var presetSettings = settings
            presetSettings.apply(preset)
            return estimate(with: presetSettings)
        }

        private func estimate(with settings: CompressionSettings) -> SavingsEstimate {
            let estimator = SavingsEstimator(settings: settings)
            return acceptedItems.reduce(SavingsEstimate(originalSize: 0, estimatedSize: 0)) { total, item in
                // Несжимаемый по прогнозу файл очередь отметит «Уже оптимален» — он остаётся как есть.
                let estimate =
                    estimator.estimate(for: item)
                    ?? SavingsEstimate(originalSize: item.fileSize, estimatedSize: item.fileSize)
                return SavingsEstimate(
                    originalSize: total.originalSize + estimate.originalSize,
                    estimatedSize: total.estimatedSize + estimate.estimatedSize)
            }
        }

        /// HDR-видео, которые H.264 переведёт в SDR.
        public var hdrToSDRCount: Int {
            guard settings.video.codec == .h264 else { return 0 }
            return acceptedItems.filter { $0.kind == .video && $0.traits.contains(.hdr) }.count
        }

        /// RAW-файлы: возможности RAW-обработки будут потеряны.
        public var rawCount: Int { acceptedItems.filter { $0.photoFormat == .raw }.count }

        /// Файлы с правками в «Фото»: правки «впекаются».
        public var editedCount: Int { acceptedItems.filter { $0.traits.contains(.edited) }.count }

        /// Замедленные видео: эффект замедления «впекается», участок замедления больше не изменить.
        public var slowMotionCount: Int {
            acceptedItems.filter { $0.kind == .video && $0.traits.contains(.slowMotion) }.count
        }

        public var canStart: Bool { !acceptedItems.isEmpty && !isStarting }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        /// Шторка появилась: взять файлы у сканера, если их не передали.
        case task
        case itemsLoaded([MediaItem], missingCount: Int)
        /// Выбор в списке изменился (iPad: шторка в правой колонке рядом со списком).
        case itemsChanged([MediaItem])
        case presetTapped(CompressionPreset)
        /// «Дополнительно» → «Сбросить»: параметры пресета из настроек пользователя.
        case resetAdvancedButtonTapped
        case advancedButtonTapped
        case cancelButtonTapped
        case startButtonTapped
        case startFailed(String)
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            /// Пачка в очереди — пора показать прогресс.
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
                            // Пока сканер не дошёл до конца, файл может найтись позже.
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
