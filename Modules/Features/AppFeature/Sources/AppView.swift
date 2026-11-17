import ComparisonFeature
import ComposableArchitecture
import CompressionRunFeature
import CompressionSetupFeature
import DesignSystem
import MediaBrowserFeature
import OnboardingFeature
import OverviewFeature
import SettingsFeature
import SwiftUI

/// Корневой экран. Макет выбирается по size class, а не по типу устройства:
/// iPad в узком окне (Split View, Slide Over) получает стек как на iPhone.
public struct AppView: View {
    @Bindable
    var store: StoreOf<AppFeature>
    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass
    @Environment(\.scenePhase)
    private var scenePhase
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @State
    private var columnVisibility = NavigationSplitViewVisibility.all
    @State
    private var setupDetent = PresentationDetent.large

    public init(store: StoreOf<AppFeature>) {
        self.store = store
    }

    private var isRegular: Bool { horizontalSizeClass == .regular }

    public var body: some View {
        LaunchSplash(phase: splashPhase) {
            store.send(.splashFinished)
        } content: {
            ZStack {
                Group {
                    if isRegular {
                        splitLayout
                    } else {
                        stackLayout
                    }
                }
                .accessibilityHidden(isOnboardingShown)

                // Онбординг — слоем поверх интерфейса, а не `fullScreenCover`: при первом запуске сплэш уходит
                // в его иллюстрацию и должен быть над ним, а модальное окно UIKit всегда выше остального.
                if let onboardingStore {
                    OnboardingView(store: onboardingStore)
                        .frame(maxWidth: 600)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: .all)
                        .accessibilityAddTraits(.isModal)
                        // Появляется под сплэшем или сразу (маршрут), уходит вниз, как модальное окно.
                        .transition(
                            .asymmetric(insertion: .identity, removal: reduceMotion ? .opacity : .move(edge: .bottom))
                        )
                        .zIndex(1)
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.25) : .smooth(duration: 0.45), value: isOnboardingShown)
        }
        // Один модификатор на шторку настроек и прогресс: «Сжать» заменяет одну шторку другой, а два отдельных
        // `.sheet` при одновременной смене теряют вторую презентацию.
        .sheet(item: sheetBinding) { store in
            switch store.case {
            case .compressionSetup(let store):
                CompressionSetupView(store: store)
                    .presentationDetents([.medium, .large], selection: $setupDetent)
            case .compressionRun(let store):
                CompressionRunView(store: store)
                    .interactiveDismissDisabled()
            case .onboarding:
                EmptyView()
            }
        }
        .onOpenURL { url in
            store.send(.openURL(url))
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            // Доступ к фото могли изменить в «Настройках», пока приложение было свёрнуто.
            if newPhase == .active, oldPhase == .background {
                store.send(.overview(.sceneBecameActive))
            }
        }
    }

    private var onboardingStore: StoreOf<OnboardingFeature>? {
        store.scope(state: \.destination?.onboarding, action: \.destination.onboarding)
    }

    private var isOnboardingShown: Bool {
        store.destination?.is(\.onboarding) == true
    }

    private var splashPhase: LaunchSplashPhase? {
        switch store.splash {
        case nil: nil
        case .waiting: .covering
        case .revealing(.overview): .revealing(.overviewSummary)
        case .revealing(.onboarding): .revealing(.onboardingIllustration)
        case .revealing(.other): .revealing(nil)
        }
    }

    /// Модальные окна, кроме онбординга. iPad (regular): шторка сжатия живёт в правой колонке, а не в окне.
    private var sheetBinding: Binding<StoreOf<AppFeature.Destination>?> {
        let destination = $store.scope(state: \.destination, action: \.destination)
        let isRegular = isRegular
        return Binding {
            guard let store = destination.wrappedValue else { return nil }
            switch store.state {
            case .compressionRun: return store
            case .compressionSetup: return isRegular ? nil : store
            case .onboarding: return nil
            }
        } set: { newValue in
            if newValue == nil {
                destination.wrappedValue = nil
            }
        }
    }

    // MARK: - iPhone и узкие окна

    private var stackLayout: some View {
        NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
            OverviewView(store: store.scope(state: \.overview, action: \.overview))
        } destination: { store in
            PathView(store: store)
        }
    }

    // MARK: - iPad: три колонки

    private var splitLayout: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            OverviewView(store: store.scope(state: \.overview, action: \.overview), layout: .sidebar)
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
        } content: {
            Group {
                if let id = store.contentColumnID,
                    let child = store.scope(state: \.path[id: id], action: \.path[id: id])
                {
                    PathView(store: child)
                } else {
                    ContentUnavailableView {
                        Label {
                            Text("Выберите категорию", bundle: .module)
                        } icon: {
                            Image(systemName: "square.grid.2x2")
                        }
                    }
                }
            }
            .environment(\.isCompressionPanelVisible, store.destination?.is(\.compressionSetup) == true)
            .navigationSplitViewColumnWidth(min: 320, ideal: 460, max: 640)
        } detail: {
            if let setup = store.scope(state: \.destination?.compressionSetup, action: \.destination.compressionSetup) {
                CompressionSetupView(store: setup)
            } else if let id = store.detailColumnID,
                let child = store.scope(state: \.path[id: id], action: \.path[id: id])
            {
                PathView(store: child)
            } else {
                ContentUnavailableView {
                    Label {
                        Text("Выберите файлы и нажмите «Сжать»", bundle: .module)
                    } icon: {
                        Image(systemName: "rectangle.compress.vertical")
                    }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        // В портрете трём колонкам тесно: боковая панель прячется и открывается кнопкой.
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= 1100
        } action: { isWide in
            columnVisibility = isWide ? .all : .doubleColumn
        }
    }
}

/// Экран из стека навигации — общий для обоих макетов.
private struct PathView: View {
    let store: StoreOf<AppFeature.Path>

    var body: some View {
        switch store.case {
        case .mediaBrowser(let store):
            MediaBrowserView(store: store)
        case .comparison(let store):
            ComparisonView(store: store)
        case .settings(let store):
            SettingsView(store: store)
        }
    }
}

#Preview("Обзор") {
    AppView(
        store: Store(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.context = .preview
        })
}

#Preview("Сравнение") {
    AppView(
        store: Store(initialState: AppFeature.State(route: .comparison(.videos, itemID: "sample"))) { AppFeature() })
}
