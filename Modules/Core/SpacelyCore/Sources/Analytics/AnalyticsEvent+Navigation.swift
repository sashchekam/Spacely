import Foundation

public enum AnalyticsScreen: String, Sendable {
    case overview, onboarding, browser, comparison, settings
    case manualSelection = "manual_selection"
    case compressionSetup = "compression_setup"
    case compressionRun = "compression_run"
}

public enum NavigationSource: String, Sendable {
    case inApp = "in_app"
    case widget
    case quickAction = "quick_action"
    case deepLink = "deep_link"
}

extension AnalyticsEvent {
    public static func screenView(_ screen: AnalyticsScreen, category: MediaCategory?, source: NavigationSource) -> Self
    {
        Self("screen_view", [.screenName: screen.rawValue, .source: source.rawValue, .category: category])
    }

    public static var tutorialBegin: Self { Self("tutorial_begin") }
    public static var tutorialComplete: Self { Self("tutorial_complete") }

    public static func libraryAccessResolved(_ access: LibraryAccess) -> Self {
        Self("library_access_resolved", [.libraryAccess: access.rawValue])
    }
}
