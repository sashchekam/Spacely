import Dependencies
import Foundation
import SpacelyCore

/// Records what a feature reports: `withDependencies { $0.analytics = recorder.client }`, then
/// `#expect(recorder.events == [.compressionStarted(…)])`.
public final class AnalyticsRecorder: Sendable {
    private struct Calls {
        var events: [AnalyticsEvent] = []
        var userProperties: [AnalyticsUserProperty] = []
        var consent: [Bool] = []
    }

    private let calls = LockIsolated(Calls())

    public init() { }

    public var events: [AnalyticsEvent] { calls.value.events }
    public var userProperties: [AnalyticsUserProperty] { calls.value.userProperties }
    /// Every `setConsent` in order.
    public var consent: [Bool] { calls.value.consent }

    public var client: AnalyticsClient {
        AnalyticsClient(
            log: { event in self.calls.withValue { $0.events.append(event) } },
            setUserProperty: { property in self.calls.withValue { $0.userProperties.append(property) } },
            setConsent: { granted in self.calls.withValue { $0.consent.append(granted) } },
            status: { AnalyticsStatus() },
            updates: { .finished }
        )
    }
}
