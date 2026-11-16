import ComposableArchitecture
import SpacelyCore

/// Обзор: хранилище, «Можно освободить ≈ X», карточки категорий, ручной выбор.
///
/// На iPhone — корневой экран, на iPad — боковая панель.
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
        /// Суммы экономии по категориям; `nil` — данных ещё нет.
        public var summary: LibrarySummary?

        public init(
            selection: Selection? = nil,
            access: LibraryAccess? = nil,
            scanPhase: LibraryScan.Phase? = nil,
            summary: LibrarySummary? = nil
        ) {
            self.selection = selection
            self.access = access
            self.scanPhase = scanPhase
            self.summary = summary
        }
    }

    public enum Selection: Hashable, Sendable {
        case category(MediaCategory)
        case settings
    }

    public enum Action: Sendable {
        /// Экран появился: проверить доступ и подписаться на сканер.
        case task
        case scanUpdated(LibraryScan.Phase, LibrarySummary)
        case categoryTapped(MediaCategory)
        case pickManuallyButtonTapped
        case settingsButtonTapped
        case delegate(Delegate)

        @CasePathable
        public enum Delegate: Sendable {
            case openCategory(MediaCategory)
            case pickManually
            case openSettings
        }
    }

    @Dependency(\.photoLibrary) var photoLibrary
    @Dependency(\.libraryScanner) var libraryScanner

    public init() {}

    private enum CancelID {
        case scan
    }

    public var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .task:
                let access = photoLibrary.authorizationStatus()
                state.access = access
                guard access.canRead else { return .none }
                return .run { [libraryScanner] send in
                    for await scan in libraryScanner.updates() {
                        // Этап 6: пресет и исключения — из настроек пользователя.
                        let summary = LibrarySummary(items: scan.items)
                        await send(.scanUpdated(scan.phase, summary))
                    }
                }
                .cancellable(id: CancelID.scan, cancelInFlight: true)

            case .scanUpdated(let phase, let summary):
                state.scanPhase = phase
                state.summary = summary
                return .none

            case .categoryTapped(let category):
                return .send(.delegate(.openCategory(category)))
            case .pickManuallyButtonTapped:
                return .send(.delegate(.pickManually))
            case .settingsButtonTapped:
                return .send(.delegate(.openSettings))
            case .delegate:
                return .none
            }
        }
    }
}
