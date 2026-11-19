import Foundation

/// `spacely://…` links for openers outside the app that don't know `AppRoute` (it lives in `AppFeature`), i.e. widgets.
/// `DeepLink` in `AppFeature` parses them; `AppRouteTests` checks they match the routes. Quick actions use the same
/// links (`quickActions` in `Project.swift`).
public enum AppLink {
    public static let scheme = "spacely"

    /// Without library access it shows onboarding or the placeholder.
    public static let overview = URL(string: "\(scheme)://overview?source=widget")!

    /// The overview with `PhotosPicker`.
    public static let manualSelection = URL(string: "\(scheme)://pick?source=widget")!

    public static func category(_ category: MediaCategory) -> URL {
        URL(string: "\(scheme)://browser/\(category.rawValue)?source=widget")!
    }
}
