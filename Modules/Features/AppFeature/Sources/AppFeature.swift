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
        @Presents public var destination: Destination.State?

        public init() {}

        public init(route: AppRoute) {
            self.init()
            apply(route)
        }
    }

    public enum Action: Sendable {
        case overview(OverviewFeature.Action)
        case path(StackActionOf<Path>)
        case destination(PresentationAction<Destination.Action>)
        /// Ссылка из `.onOpenURL`.
        case openURL(URL)
        case deepLink(DeepLink)
    }

    public init() {}

    public var body: some ReducerOf<Self> {
        Scope(state: \.overview, action: \.overview) {
            OverviewFeature()
        }
        Reduce { state, action in
            switch action {
            case .overview(.delegate(let delegate)):
                switch delegate {
                case .openCategory(let category):
                    state.path = StackState([.mediaBrowser(MediaBrowserFeature.State(category: category))])
                case .openSettings:
                    state.path = StackState([.settings(SettingsFeature.State())])
                case .pickManually:
                    // Этап 6: сначала PhotosPicker, затем шторка с выбранными файлами.
                    state.destination = .compressionSetup(CompressionSetupFeature.State(category: nil))
                }
                return .none

            case .path(.element(let id, .mediaBrowser(.delegate(let delegate)))):
                switch delegate {
                case .compress(let category):
                    state.destination = .compressionSetup(CompressionSetupFeature.State(category: category))
                case .compare(let itemID):
                    // Сравнение заменяет всё, что открыто после списка (на iPad — правая колонка).
                    state.path.pop(to: id)
                    state.path.append(.comparison(ComparisonFeature.State(itemID: itemID)))
                }
                return .none

            case .destination(.presented(.onboarding(.delegate(.finished)))):
                state.destination = nil
                // Обзор перепроверяет доступ и, если он есть, запускает сканер.
                return .send(.overview(.task))

            case .destination(.presented(.compressionSetup(.delegate(.start)))):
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

        // Подсветка в боковой панели всегда следует за открытым экраном.
        Reduce { state, _ in
            state.overview.selection = state.sidebarSelection
            return .none
        }
    }
}

extension AppFeature.Path.State: Equatable, Sendable {}
extension AppFeature.Path.Action: Sendable {}
extension AppFeature.Destination.State: Equatable, Sendable {}
extension AppFeature.Destination.Action: Sendable {}

extension AppFeature.State {
    /// Приводит навигацию к маршруту целиком: стек и модальный экран.
    mutating func apply(_ route: AppRoute) {
        destination = nil
        switch route {
        case .overview:
            path = StackState()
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
        overview.selection = sidebarSelection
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
