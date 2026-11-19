import ComparisonFeature
import ComposableArchitecture
import CompressionRunFeature
import CompressionSetupFeature
import DebugMenuFeature
import Foundation
import MediaBrowserFeature
import OnboardingFeature
import OverviewFeature
import SettingsFeature
import SpacelyCore
import os

/// Root reducer: connects features and owns navigation.
///
/// Features don't know about each other: they report intents via `delegate` actions and only this reducer decides on
/// transitions. The same state is rendered by `NavigationStack` on iPhone and `NavigationSplitView` on iPad (see
/// `AppView`).
@Reducer
public struct AppFeature {
    /// Pushed on iPhone, shown in columns on iPad.
    @Reducer
    public enum Path {
        case mediaBrowser(MediaBrowserFeature)
        case comparison(ComparisonFeature)
        case settings(SettingsFeature)
    }

    @Reducer
    public enum Destination {
        case onboarding(OnboardingFeature)
        case compressionSetup(CompressionSetupFeature)
        case compressionRun(CompressionRunFeature)
    }

    @ObservableState
    public struct State: Equatable, Sendable {
        var analyticsInitialized = false
        var lastVisit: ScreenVisit?
        var navigationSource = NavigationSource.inApp

        public var overview = OverviewFeature.State()
        public var path = StackState<Path.State>()
        @Presents
        public var destination: Destination.State?
        /// Not a `Destination`: it opens over whatever is on screen, including a sheet, without closing it.
        @Presents
        public var debugMenu: DebugMenuFeature.State?
        /// `nil` when there's none: launched with a route, or the splash is already gone.
        public var splash: Splash?

        public init(splash: Splash? = nil) {
            self.splash = splash
        }

        public init(route: AppRoute) {
            self.init()
            apply(route)
        }
    }

    /// Covers the UI until it's clear which screen to open first, then transitions into it.
    public enum Splash: Equatable, Sendable {
        /// The overview hasn't checked library access yet.
        case waiting
        case revealing(FirstScreen)
    }

    public enum FirstScreen: Equatable, Sendable {
        case overview
        /// The user hasn't been asked for library access yet.
        case onboarding
        /// A launch link opened another screen: the splash just dissolves.
        case other
    }

    public enum Action: Sendable {
        case overview(OverviewFeature.Action)
        case path(StackActionOf<Path>)
        case destination(PresentationAction<Destination.Action>)
        case debugMenu(PresentationAction<DebugMenuFeature.Action>)
        /// Debug builds only (`UIWindow.motionEnded` in the app target).
        case deviceShaken
        /// The app launched.
        case task
        /// Back from the background.
        case returnedToForeground
        case openURL(URL)
        case deepLink(DeepLink, source: NavigationSource = .inApp)
        case splashFinished
        /// `UserSettings.sharesAnalytics` at launch and after every change.
        case analyticsConsentChanged(Bool)
    }

    @Dependency(\.remoteConfig)
    var remoteConfig
    @Dependency(\.analytics)
    var analytics

    public init() { }

    public var body: some ReducerOf<Self> {
        Scope(\.overview, action: \.overview) {
            OverviewFeature()
        }
        Reduce { state, action in
            switch action {
            case .overview(.delegate(let delegate)):
                switch delegate {
                case .accessRequired:
                    // Onboarding only if nothing is presented on top (e.g. by a launch route).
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
                    // Comparison replaces everything opened after the list (on iPad, the right column instead of the
                    // setup panel).
                    state.closeCompressionSetupPanel()
                    state.path.pop(to: id)
                    state.path.append(.comparison(ComparisonFeature.State(itemID: itemID)))
                }
                return .none

            case .destination(.presented(.onboarding(.delegate(.finished)))):
                state.destination = nil
                // The overview rechecks access and starts the scanner if it was granted.
                return .send(.overview(.sceneBecameActive))

            case .destination(.presented(.compressionSetup(.delegate(.started)))):
                state.destination = .compressionRun(CompressionRunFeature.State())
                return .none

            case .openURL(let url):
                guard let link = DeepLink(url: url) else {
                    Logger.navigation.error("Unknown link: \(url.absoluteString, privacy: .public)")
                    return .none
                }
                let widget =
                    URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains(
                        URLQueryItem(name: "source", value: "widget")) == true
                return .send(.deepLink(link, source: widget ? .widget : .deepLink))

            case .deepLink(.route(let route), _):
                state.apply(route)
                return .none

            case .splashFinished:
                state.splash = nil
                return .none

            case .task:
                return .merge(refreshRemoteConfig(), followAnalyticsConsent())

            case .analyticsConsentChanged:
                return .none

            case .returnedToForeground:
                // Photo access may have changed in Settings while the app was in the background.
                return .merge(.send(.overview(.sceneBecameActive)), refreshRemoteConfig())

            case .deviceShaken:
                if state.debugMenu == nil {
                    state.debugMenu = DebugMenuFeature.State()
                }
                return .none

            case .deepLink(.dumpState, _):
                var dump = ""
                customDump(state, to: &dump)
                // Not a log: `scripts/sim.sh state` reads the app's stdout, and the unified log truncates long
                // messages.
                // swiftlint:disable:next no_print
                return .run { [dump] _ in print("[Spacely] AppFeature.State:\n\(dump)") }

            case .overview, .path, .destination, .debugMenu:
                return .none
            }
        }
        .forEach(\.path, action: \.path)
        .ifLet(\.$destination, action: \.destination)
        .ifLet(\.$debugMenu, action: \.debugMenu) {
            DebugMenuFeature()
        }

        Reduce { state, action in
            // The sidebar highlight always follows the open screen.
            state.overview.selection = state.sidebarSelection
            state.syncCompressionSetupWithBrowser()
            state.revealSplashIfReady()
            return trackNavigation(state: &state, action: action)
        }
    }
}

extension AppFeature {
    /// Firebase serves its cache if the last fetch is recent enough, so this is cheap to call often.
    private func refreshRemoteConfig() -> Effect<Action> {
        .run { [remoteConfig] _ in await remoteConfig.refresh(false) }
    }

    /// Applies the choice at launch (the publisher starts with the current value), then follows it. Until then analytics
    /// sends nothing (`AnalyticsReporter`).
    private func followAnalyticsConsent() -> Effect<Action> {
        @SharedReader(.userSettings)
        var settings
        return .publisher {
            $settings.publisher.map(\.sharesAnalytics).removeDuplicates()
                .map { Action.analyticsConsentChanged($0) }
        }
        .cancellable(id: CancelID.analyticsConsent, cancelInFlight: true)
    }

    private enum CancelID {
        case analyticsConsent
    }
}

extension AppFeature.Path.State: Equatable, Sendable { }
extension AppFeature.Path.Action: Sendable { }
extension AppFeature.Destination.State: Equatable, Sendable { }
extension AppFeature.Destination.Action: Sendable { }

extension AppFeature.State {
    /// Sets the whole navigation state: stack, modal screen and manual selection.
    mutating func apply(_ route: AppRoute) {
        let onboarding = destination?.onboarding
        destination = nil
        debugMenu = nil
        overview.isPickerPresented = false
        switch route {
        case .overview:
            path = StackState()
        case .manualSelection:
            path = StackState()
            // Without access there's nothing to pick. At launch access isn't checked yet; the overview does it
            // (`task`).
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
        case .debugMenu(let screen):
            path = StackState()
            debugMenu = DebugMenuFeature.State(screen: screen)
        }
        // Until the user is asked for library access, onboarding stays on top of any screen (link, quick action):
        // without access screens are empty, and the overview itself requests onboarding only at launch.
        if overview.access == .notDetermined, destination == nil {
            destination = .onboarding(onboarding ?? OnboardingFeature.State())
        }
        overview.selection = sidebarSelection
    }

    /// The splash goes away once it's clear what's under it: the overview has checked access and, if the user hasn't
    /// been asked yet, onboarding has opened (the overview requests it right after the check, in the same action).
    mutating func revealSplashIfReady() {
        guard splash == .waiting, let access = overview.access else { return }
        if case .onboarding = destination {
            splash = .revealing(.onboarding)
        } else if access != .notDetermined {
            splash = .revealing(path.isEmpty && destination == nil ? .overview : .other)
        }
    }

    /// iPad: the setup panel in the right column belongs to the open list and closes when navigating elsewhere. On
    /// iPhone the sheet covers the whole screen, so such transitions can't happen.
    mutating func closeCompressionSetupPanel() {
        if case .compressionSetup = destination {
            destination = nil
        }
    }

    /// iPad: the setup panel next to the list follows the list's selection. On iPhone the sheet covers the list, so the
    /// selection doesn't change.
    mutating func syncCompressionSetupWithBrowser() {
        guard case .compressionSetup(var setup) = destination, setup.followsBrowserSelection, !setup.isStarting,
            case .mediaBrowser(let browser) = path.first, browser.category == setup.category
        else { return }
        let items = browser.selectedItems
        guard setup.items != items else { return }
        setup.items = items
        destination = .compressionSetup(setup)
    }

    /// Determined by the first screen in the stack.
    var sidebarSelection: OverviewFeature.Selection? {
        switch path.first {
        case .mediaBrowser(let browser): .category(browser.category)
        case .settings: .settings
        case .comparison, nil: nil
        }
    }

    /// iPad's middle column: a category list or settings.
    var contentColumnID: StackElementID? {
        guard let id = path.ids.first else { return nil }
        switch path[id: id] {
        case .mediaBrowser, .settings: return id
        case .comparison, nil: return nil
        }
    }

    /// iPad's right column: the last screen after the middle column.
    var detailColumnID: StackElementID? {
        guard path.count > 1, let id = path.ids.last else { return nil }
        return id
    }
}
