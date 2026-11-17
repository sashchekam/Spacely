import ComparisonFeature
import ComposableArchitecture
import CompressionRunFeature
import CompressionSetupFeature
import Foundation
import MediaBrowserFeature
import OnboardingFeature
import OverviewFeature
import SettingsFeature
import SpacelyCore

/// Корневой редьюсер: связывает фичи и управляет навигацией.
///
/// Фичи не знают друг о друге — они сообщают о намерениях через `delegate`-действия,
/// а переходы решает только этот редьюсер. Одно и то же состояние рисуется
/// `NavigationStack` на iPhone и `NavigationSplitView` на iPad (см. `AppView`).
@Reducer
public struct AppFeature {
    /// Экраны, которые открываются «вглубь»: на iPhone — push, на iPad — колонки.
    @Reducer
    public enum Path {
        case mediaBrowser(MediaBrowserFeature)
        case comparison(ComparisonFeature)
        case settings(SettingsFeature)
    }

    /// Модальные экраны.
    @Reducer
    public enum Destination {
        case onboarding(OnboardingFeature)
        case compressionSetup(CompressionSetupFeature)
        case compressionRun(CompressionRunFeature)
    }

    @ObservableState
    public struct State: Equatable, Sendable {
        public var overview = OverviewFeature.State()
        public var path = StackState<Path.State>()
        @Presents
        public var destination: Destination.State?
        /// Сплэш при запуске; `nil` — его нет: запуск с маршрутом или сплэш уже ушёл.
        public var splash: Splash?

        public init(splash: Splash? = nil) {
            self.splash = splash
        }

        public init(route: AppRoute) {
            self.init()
            apply(route)
        }
    }

    /// Сплэш закрывает интерфейс, пока не ясно, какой экран открыть первым, и уходит в него.
    public enum Splash: Equatable, Sendable {
        /// Обзор ещё не проверил доступ к галерее.
        case waiting
        case revealing(FirstScreen)
    }

    /// Экран, который открывается из-под сплэша.
    public enum FirstScreen: Equatable, Sendable {
        case overview
        /// Пользователя ещё не спрашивали о доступе к галерее.
        case onboarding
        /// Ссылка при запуске открыла другой экран — сплэш просто растворяется.
        case other
    }

    public enum Action: Sendable {
        case overview(OverviewFeature.Action)
        case path(StackActionOf<Path>)
        case destination(PresentationAction<Destination.Action>)
        /// Ссылка из `.onOpenURL`.
        case openURL(URL)
        case deepLink(DeepLink)
        /// Анимация сплэша закончилась.
        case splashFinished
    }

    public init() { }

    public var body: some ReducerOf<Self> {
        Scope(state: \.overview, action: \.overview) {
            OverviewFeature()
        }
        Reduce { state, action in
            switch action {
            case .overview(.delegate(let delegate)):
                switch delegate {
                case .accessRequired:
                    // Онбординг — только если сверху ничего не открыто (например, маршрутом при запуске).
                    if state.destination == nil {
                        state.destination = .onboarding(OnboardingFeature.State())
                    }
                case .openCategory(let category):
                    state.closeCompressionSetupPanel()
                    state.path = StackState([.mediaBrowser(MediaBrowserFeature.State(category: category))])
                case .openSettings:
                    state.closeCompressionSetupPanel()
                    state.path = StackState([.settings(SettingsFeature.State())])
                case .compress(let assetIDs):
                    state.destination = .compressionSetup(CompressionSetupFeature.State(assetIDs: assetIDs))
                case .openCompressionRun:
                    state.destination = .compressionRun(CompressionRunFeature.State())
                }
                return .none

            case .path(.element(let id, .mediaBrowser(.delegate(let delegate)))):
                switch delegate {
                case .compress(let category, let items):
                    state.destination = .compressionSetup(
                        CompressionSetupFeature.State(category: category, items: items))
                case .compare(let itemID):
                    // Сравнение заменяет всё, что открыто после списка (на iPad — правая колонка вместо шторки).
                    state.closeCompressionSetupPanel()
                    state.path.pop(to: id)
                    state.path.append(.comparison(ComparisonFeature.State(itemID: itemID)))
                }
                return .none

            case .destination(.presented(.onboarding(.delegate(.finished)))):
                state.destination = nil
                // Обзор перепроверяет доступ и, если он появился, запускает сканер.
                return .send(.overview(.sceneBecameActive))

            case .destination(.presented(.compressionSetup(.delegate(.started)))):
                state.destination = .compressionRun(CompressionRunFeature.State())
                return .none

            case .openURL(let url):
                guard let link = DeepLink(url: url) else {
                    print("[Spacely] Неизвестная ссылка: \(url.absoluteString)")
                    return .none
                }
                return .send(.deepLink(link))

            case .deepLink(.route(let route)):
                state.apply(route)
                return .none

            case .splashFinished:
                state.splash = nil
                return .none

            case .deepLink(.dumpState):
                var dump = ""
                customDump(state, to: &dump)
                return .run { [dump] _ in print("[Spacely] AppFeature.State:\n\(dump)") }

            case .overview, .path, .destination:
                return .none
            }
        }
        .forEach(\.path, action: \.path)
        .ifLet(\.$destination, action: \.destination)

        Reduce { state, _ in
            // Подсветка в боковой панели всегда следует за открытым экраном.
            state.overview.selection = state.sidebarSelection
            state.syncCompressionSetupWithBrowser()
            state.revealSplashIfReady()
            return .none
        }
    }
}

extension AppFeature.Path.State: Equatable, Sendable { }
extension AppFeature.Path.Action: Sendable { }
extension AppFeature.Destination.State: Equatable, Sendable { }
extension AppFeature.Destination.Action: Sendable { }

extension AppFeature.State {
    /// Приводит навигацию к маршруту целиком: стек, модальный экран и выбор файлов вручную.
    mutating func apply(_ route: AppRoute) {
        let onboarding = destination?.onboarding
        destination = nil
        overview.isPickerPresented = false
        switch route {
        case .overview:
            path = StackState()
        case .manualSelection:
            path = StackState()
            // Без доступа выбирать не из чего. При запуске доступ ещё не проверен — это сделает обзор (`task`).
            overview.isPickerPresented = overview.access?.canRead ?? true
        case .onboarding:
            path = StackState()
            destination = .onboarding(OnboardingFeature.State())
        case .browser(let category):
            path = StackState([.mediaBrowser(MediaBrowserFeature.State(category: category))])
        case .comparison(let category, let itemID):
            path = StackState([
                .mediaBrowser(MediaBrowserFeature.State(category: category)),
                .comparison(ComparisonFeature.State(itemID: itemID)),
            ])
        case .settings:
            path = StackState([.settings(SettingsFeature.State())])
        case .compressionSetup(let category):
            path = StackState(category.map { [.mediaBrowser(MediaBrowserFeature.State(category: $0))] } ?? [])
            destination = .compressionSetup(CompressionSetupFeature.State(category: category))
        case .compressionRun:
            path = StackState()
            destination = .compressionRun(CompressionRunFeature.State())
        }
        // Пока пользователя не спросили о доступе к галерее, онбординг остаётся поверх любого экрана (ссылка, быстрое
        // действие на иконке): без доступа экраны пусты, а сам обзор просит онбординг только при запуске.
        if overview.access == .notDetermined, destination == nil {
            destination = .onboarding(onboarding ?? OnboardingFeature.State())
        }
        overview.selection = sidebarSelection
    }

    /// Сплэш уходит, когда ясно, какой экран под ним: обзор проверил доступ к галерее, а если пользователя ещё
    /// не спрашивали — открылся онбординг (о нём обзор просит следом за проверкой, тем же действием).
    mutating func revealSplashIfReady() {
        guard splash == .waiting, let access = overview.access else { return }
        if case .onboarding = destination {
            splash = .revealing(.onboarding)
        } else if access != .notDetermined {
            splash = .revealing(path.isEmpty && destination == nil ? .overview : .other)
        }
    }

    /// iPad: шторка сжатия в правой колонке относится к открытому списку — при переходе к другому экрану она
    /// закрывается. На iPhone шторка закрывает весь экран, и такие переходы из-под неё невозможны.
    mutating func closeCompressionSetupPanel() {
        if case .compressionSetup = destination {
            destination = nil
        }
    }

    /// iPad: шторка сжатия открыта в правой колонке рядом со списком — её файлы следуют за выбором в списке.
    /// На iPhone шторка закрывает список, и выбор в нём не меняется.
    mutating func syncCompressionSetupWithBrowser() {
        guard case .compressionSetup(var setup) = destination, setup.followsBrowserSelection, !setup.isStarting,
            case .mediaBrowser(let browser) = path.first, browser.category == setup.category
        else { return }
        let items = browser.selectedItems
        guard setup.items != items else { return }
        setup.items = items
        destination = .compressionSetup(setup)
    }

    /// Что выделить в боковой панели — определяется первым экраном стека.
    var sidebarSelection: OverviewFeature.Selection? {
        switch path.first {
        case .mediaBrowser(let browser): .category(browser.category)
        case .settings: .settings
        case .comparison, nil: nil
        }
    }

    /// Экран средней колонки на iPad: список категории или настройки.
    var contentColumnID: StackElementID? {
        guard let id = path.ids.first else { return nil }
        switch path[id: id] {
        case .mediaBrowser, .settings: return id
        case .comparison, nil: return nil
        }
    }

    /// Экран правой колонки на iPad: последний экран после средней колонки.
    var detailColumnID: StackElementID? {
        guard path.count > 1, let id = path.ids.last else { return nil }
        return id
    }
}
