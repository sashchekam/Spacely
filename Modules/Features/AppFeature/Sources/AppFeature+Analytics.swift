import ComposableArchitecture
import SpacelyCore

extension AppFeature {
    struct ScreenVisit: Equatable, Sendable {
        var screen: AnalyticsScreen
        var category: MediaCategory?
    }

    func trackNavigation(state: inout State, action: Action) -> Effect<Action> {
        var consent: Bool?
        if case .analyticsConsentChanged(let granted) = action {
            consent = granted
            state.analyticsInitialized = true
        }
        if case .deepLink(.route, let source) = action {
            state.navigationSource = source
        }
        var events: [AnalyticsEvent] = []
        if state.analyticsInitialized, let visit = state.visibleVisit {
            if visit != state.lastVisit {
                events.append(.screenView(visit.screen, category: visit.category, source: state.navigationSource))
                if visit.screen == .onboarding { events.append(.tutorialBegin) }
                state.lastVisit = visit
            }
            state.navigationSource = .inApp
        }
        guard consent != nil || !events.isEmpty else { return .none }
        return .run { [analytics, consent, events] _ in
            if let consent { analytics.setConsent(consent) }
            for event in events { analytics.log(event) }
        }
    }
}

extension AppFeature.State {
    var visibleVisit: AppFeature.ScreenVisit? {
        guard splash == nil, debugMenu == nil else { return nil }
        switch destination {
        case .onboarding: return .init(screen: .onboarding)
        case .compressionSetup(let setup): return .init(screen: .compressionSetup, category: setup.category)
        case .compressionRun: return .init(screen: .compressionRun)
        case nil: break
        }
        if overview.isPickerPresented { return .init(screen: .manualSelection) }
        switch path.last {
        case .mediaBrowser(let browser): return .init(screen: .browser, category: browser.category)
        case .comparison: return .init(screen: .comparison)
        case .settings: return .init(screen: .settings)
        case nil: return .init(screen: .overview)
        }
    }
}
