import FirebaseAnalytics
import Foundation
import SpacelyCore

/// Firebase Analytics (product `FirebaseAnalyticsCore`: no IDFA, no ads attribution).
///
/// Info.plist (`Project.swift`) turns collection off until the app applies the user's consent, and turns off what
/// isn't needed: automatic screen reporting (SwiftUI shows up as `UIHostingController`), IDFV, ad network registration,
/// ad consent.
public struct FirebaseAnalyticsSink: AnalyticsSink {
    /// `nil` without `GoogleService-Info.plist`.
    public init?() {
        guard FirebaseSetup.configure() else { return nil }
    }

    public func log(_ event: AnalyticsEvent) {
        var parameters: [String: Any] = [:]
        for (parameter, value) in event.parameters {
            switch value {
            case .string(let text): parameters[parameter.name] = text
            case .integer(let number): parameters[parameter.name] = number
            case .decimal(let number): parameters[parameter.name] = number
            }
        }
        Analytics.logEvent(event.name, parameters: parameters.isEmpty ? nil : parameters)
    }

    public func setUserProperty(_ value: String?, forName name: String) {
        Analytics.setUserProperty(value, forName: name)
    }

    /// Ad consent stays denied whatever the user chose: the app shows no ads and doesn't track.
    public func setCollectionEnabled(_ enabled: Bool) {
        Analytics.setConsent([
            .analyticsStorage: enabled ? .granted : .denied,
            .adStorage: .denied,
            .adUserData: .denied,
            .adPersonalization: .denied,
        ])
        Analytics.setAnalyticsCollectionEnabled(enabled)
    }
}
