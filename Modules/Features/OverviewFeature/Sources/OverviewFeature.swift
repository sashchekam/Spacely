import ComposableArchitecture
import Foundation
import SpacelyCore

/// Обзор: хранилище, «Можно освободить ≈ X», карточки категорий, ручной выбор.
///
/// На iPhone — корневой экран, на iPad — боковая панель. Отвечает и за доступ к галерее: без ответа
/// пользователя просит `AppFeature` показать онбординг, при ограниченном доступе показывает баннер,
/// при отказе — заглушку с «Открыть Настройки».
@Reducer
public struct OverviewFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Что открыто справа (подсветка в боковой панели на iPad). Задаёт `AppFeature`.
        public var selection: Selection?
        /// Доступ к галерее; `nil` — ещё не проверен.
        public var access: LibraryAccess?
        /// Чем занят сканер; `nil` — данных ещё нет.
        public var scanPhase: LibraryScan.Phase?
        /// Суммы экономии по категориям с настройками пользователя; `nil` — данных ещё нет.
        public var summary: LibrarySummary?
        /// Объём и свободное место для индикатора хранилища; `nil` — ещё не прочитаны.
        public var storage: DeviceStorage?
        /// Пачка в очереди сжатия — карточка «Сжатие» и баннер «Сжатие прервано»; `nil` — очередь пуста.
        public var queue: QueueSummary?
        /// Открыт `PhotosPicker` («Выбрать вручную»).
        public var isPickerPresented = false
        /// Файлы последнего сканирования — для пересчёта сумм при смене настроек.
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

        /// Карточки категорий: «Крупные видео» показываются отдельно, только если такие есть.
        public static let mainCategories: [MediaCategory] = [.videos, .raw, .screenshots, .photos]

        /// «Анализируем галерею»: доступ есть, а сумм ещё нет — сканер читает кэш или проходит галерею с нуля
        /// (первый запуск, пересканирование после смены доступа). Суммы и категории появляются разом, когда
        /// сканер закончил, а не растут на глазах.
        public var isAnalyzingLibrary: Bool {
            access?.canRead == true && summary == nil
        }

        /// Сканер проходит галерею с нуля, а готовых сумм нет: `items` неполные, считать по ним суммы рано.
        var isScanningWithoutSummary: Bool {
            guard summary == nil else { return false }
            switch scanPhase {
            case nil, .scanning: return true
            case .updating, .upToDate: return false
            }
        }
    }

    /// Очередь сжатия коротко: без списка задач, чтобы обзор не перерисовывался на каждый процент.
    public struct QueueSummary: Equatable, Sendable {
        public var status: CompressionQueueState.Status
        public var finishedCount: Int
        public var totalCount: Int
        /// Общий прогресс, округлённый до процента.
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
        /// Экран появился: проверить доступ, подписаться на сканер, очередь и настройки.
        case task
        /// Приложение снова на экране: доступ могли изменить в «Настройках».
        case sceneBecameActive
        case scanUpdated(LibraryScan)
        /// Настройки пользователя изменились (значение — из уведомления: `@Shared` сообщает о нём до записи).
        case settingsChanged(UserSettings)
        case summaryComputed(LibrarySummary)
        case storageLoaded(DeviceStorage)
        case queueUpdated(QueueSummary?)
        /// «Продолжить» в баннере «Сжатие прервано».
        case resumeCompressionButtonTapped
        /// Карточка «Сжатие» — открыть прогресс или результат.
        case compressionRowTapped
        case categoryTapped(MediaCategory)
        case pickManuallyButtonTapped
        /// `PhotosPicker` вернул выбранные файлы (`localIdentifier`).
        case manualSelectionPicked([String])
        case settingsButtonTapped
        /// «Открыть Настройки» — системные настройки приложения (доступ к фото).
        case openSystemSettingsButtonTapped
        /// Ограниченный доступ: «Выбрать другие фото».
        case selectMorePhotosButtonTapped
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            /// Пользователя ещё не спрашивали о доступе — показать онбординг.
            case accessRequired
            case openCategory(MediaCategory)
            /// Сжать файлы, выбранные вручную.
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

    /// `UIApplication.openSettingsURLString`: настройки приложения в «Настройках».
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
                    // Выбор файлов, открытый ссылкой при запуске, без доступа к галерее бесполезен.
                    state.isPickerPresented = false
                }
                var effects: [Effect<Action>] = [loadStorage()]
                if access == .notDetermined {
                    effects.append(.send(.delegate(.accessRequired)))
                }
                if access.canRead {
                    effects.append(observeLibrary(state))
                } else {
                    // Сумм без доступа не будет — виджет предложит открыть приложение.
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
                        // Ограниченный ↔ полный: кэш сканера собран по другому набору файлов.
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
                    // Сканирование с нуля без готовых сумм (пустой кэш сброшен после смены доступа — тоже): обзор
                    // показывает анализ галереи до конца, а не суммы, которые растут с каждой пачкой.
                    state.summary = nil
                    return .cancel(id: CancelID.summary)
                }
                return computeSummary(items: scan.items, settings: state.settings)

            case .settingsChanged(let settings):
                // Во время анализа суммы не считаются — их посчитает конец сканирования с новыми настройками.
                guard !state.isScanningWithoutSummary else { return .none }
                return computeSummary(items: state.items, settings: settings)

            case .summaryComputed(let summary):
                state.summary = summary
                // Виджет видит то же, что обзор: итог считается только по полным данным сканера.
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

    /// Сканер, очередь и настройки пользователя: поток не завершается, пока экран на месте.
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
                // Колонки сетки на суммы не влияют — их смена ничего не пересчитывает.
                settings.publisher.removeDuplicates { $0.ignoringLayout == $1.ignoringLayout }.dropFirst()
                    .map { Action.settingsChanged($0) }
            }
            .cancellable(id: CancelID.settings, cancelInFlight: true)
        )
    }

    /// Снимок для виджетов; новый отменяет ещё не записанный прежний.
    private func updateWidget(_ snapshot: WidgetSnapshot) -> Effect<Action> {
        .run { [widgetSnapshot] _ in await widgetSnapshot.update(snapshot) }
            .cancellable(id: CancelID.widget, cancelInFlight: true)
    }

    /// Суммы считаются вне главного потока: в большой галерее это десятки тысяч прогнозов.
    private func computeSummary(items: [MediaItem], settings: UserSettings) -> Effect<Action> {
        .run { send in
            await send(.summaryComputed(LibrarySummary(items: items, settings: settings)))
        }
        .cancellable(id: CancelID.summary, cancelInFlight: true)
    }
}
