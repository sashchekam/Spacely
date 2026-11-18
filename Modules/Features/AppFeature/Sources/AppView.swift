import ComparisonFeature
import ComposableArchitecture
import CompressionRunFeature
import CompressionSetupFeature
import DebugMenuFeature
import DesignSystem
import MediaBrowserFeature
import OnboardingFeature
import OverviewFeature
import SettingsFeature
import SwiftUI

/// The layout follows the size class, not the device: an iPad in a narrow window (Split View, Slide Over) gets the
/// iPhone stack.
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

                // Onboarding is a layer, not a `fullScreenCover`: on first launch the splash transitions into its
                // illustration and must stay above it, while a UIKit modal is always on top of everything.
                if let onboardingStore {
                    OnboardingView(store: onboardingStore)
                        .frame(maxWidth: 600)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(uiColor: .systemBackground), ignoresSafeAreaEdges: .all)
                        .accessibilityAddTraits(.isModal)
                        // Appears under the splash or right away (route), leaves downwards like a modal.
                        .transition(
                            .asymmetric(insertion: .identity, removal: reduceMotion ? .opacity : .move(edge: .bottom))
                        )
                        .zIndex(1)
                }
            }
            .animation(reduceMotion ? .easeOut(duration: 0.25) : .smooth(duration: 0.45), value: isOnboardingShown)
        }
        // One modifier for every sheet at the root: "Compress" swaps the setup sheet for progress, a link replaces the
        // debug menu with progress, and two separate `.sheet`s changing at once lose the second presentation.
        .sheet(item: rootSheet) { sheet in
            switch sheet {
            case .destination(let store):
                destinationSheet(store)
                    // Over a sheet the debug menu is presented by that sheet: the root is already presenting one.
                    .sheet(item: $store.scope(\.$debugMenu, action: \.debugMenu)) { store in
                        DebugMenuView(store: store)
                    }
            case .debugMenu(let store):
                DebugMenuView(store: store)
            }
        }
        .onOpenURL { url in
            store.send(.openURL(url))
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            // Photo access may have changed in Settings while the app was in the background.
            if newPhase == .active, oldPhase == .background {
                store.send(.overview(.sceneBecameActive))
            }
        }
    }

    private var onboardingStore: StoreOf<OnboardingFeature>? {
        store.scope(\.destination?.onboarding, action: \.destination.onboarding)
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

    /// A destination sheet, or the debug menu when there's none (otherwise it opens over that sheet).
    private var rootSheet: Binding<RootSheet?> {
        let destination = sheetBinding
        let debugMenu = $store.scope(\.$debugMenu, action: \.debugMenu)
        return Binding {
            if let store = destination.wrappedValue {
                return .destination(store)
            }
            return debugMenu.wrappedValue.map(RootSheet.debugMenu)
        } set: { newValue in
            guard newValue == nil else { return }
            if destination.wrappedValue != nil {
                destination.wrappedValue = nil
            } else {
                debugMenu.wrappedValue = nil
            }
        }
    }

    @ViewBuilder
    private func destinationSheet(_ store: StoreOf<AppFeature.Destination>) -> some View {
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

    /// All modals except onboarding. iPad (regular): the setup panel lives in the right column, not in a sheet.
    private var sheetBinding: Binding<StoreOf<AppFeature.Destination>?> {
        let destination = $store.scope(\.$destination, action: \.destination)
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

    // MARK: - iPhone and narrow windows

    private var stackLayout: some View {
        NavigationStack(path: $store.scope(\.path, action: \.path)) {
            OverviewView(store: store.scope(\.overview, action: \.overview))
        } destination: { store in
            PathView(store: store)
        }
    }

    // MARK: - iPad: three columns

    private var splitLayout: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            OverviewView(store: store.scope(\.overview, action: \.overview), layout: .sidebar)
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
        } content: {
            Group {
                if let id = store.contentColumnID,
                    let child = store.scope(\.path[id: id], action: \.path[id: id])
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
            if let setup = store.scope(\.destination?.compressionSetup, action: \.destination.compressionSetup) {
                CompressionSetupView(store: setup)
            } else if let id = store.detailColumnID,
                let child = store.scope(\.path[id: id], action: \.path[id: id])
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
        // Three columns are cramped in portrait: the sidebar hides behind a button.
        .onGeometryChange(for: Bool.self) { proxy in
            proxy.size.width >= 1100
        } action: { isWide in
            columnVisibility = isWide ? .all : .doubleColumn
        }
    }
}

private enum RootSheet: Identifiable {
    case destination(StoreOf<AppFeature.Destination>)
    case debugMenu(StoreOf<DebugMenuFeature>)

    var id: ObjectIdentifier {
        switch self {
        case .destination(let store): ObjectIdentifier(store)
        case .debugMenu(let store): ObjectIdentifier(store)
        }
    }
}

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
