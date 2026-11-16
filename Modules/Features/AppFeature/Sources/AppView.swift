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
    @Bindable var store: StoreOf<AppFeature>
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// По умолчанию iPad в портрете показывает только правую колонку — просим все три.
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    public init(store: StoreOf<AppFeature>) {
        self.store = store
    }

    public var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                splitLayout
            } else {
                stackLayout
            }
        }
        .sheet(
            item: $store.scope(state: \.destination?.compressionSetup, action: \.destination.compressionSetup)
        ) { store in
            CompressionSetupView(store: store)
                .presentationDetents([.medium, .large])
        }
        .sheet(
            item: $store.scope(state: \.destination?.compressionRun, action: \.destination.compressionRun)
        ) { store in
            CompressionRunView(store: store)
                .interactiveDismissDisabled()
        }
        .fullScreenCover(
            item: $store.scope(state: \.destination?.onboarding, action: \.destination.onboarding)
        ) { store in
            OnboardingView(store: store)
                .frame(maxWidth: 600)
        }
        .onOpenURL { url in
            store.send(.openURL(url))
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
            OverviewView(store: store.scope(state: \.overview, action: \.overview))
        } content: {
            if let id = store.contentColumnID,
                let child = store.scope(state: \.path[id: id], action: \.path[id: id])
            {
                PathView(store: child)
            } else {
                PlaceholderScreen(
                    LocalizedStringResource("Выберите категорию", bundle: .module), systemImage: "square.grid.2x2")
            }
        } detail: {
            if let id = store.detailColumnID,
                let child = store.scope(state: \.path[id: id], action: \.path[id: id])
            {
                PathView(store: child)
            } else {
                PlaceholderScreen(LocalizedStringResource("Выберите файл", bundle: .module), systemImage: "photo")
            }
        }
        .navigationSplitViewStyle(.balanced)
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
    AppView(store: Store(initialState: AppFeature.State()) { AppFeature() })
}

#Preview("Сравнение") {
    AppView(
        store: Store(initialState: AppFeature.State(route: .comparison(.videos, itemID: "sample"))) { AppFeature() })
}
