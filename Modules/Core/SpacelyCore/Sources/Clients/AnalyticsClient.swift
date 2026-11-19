import Dependencies
import DependenciesMacros
import Foundation

/// Analytics (Firebase Analytics). Events and user properties are declared in SpacelyCore (`AnalyticsEvent`,
/// `AnalyticsUserProperty`).
///
/// A feature logs from an effect, once the fact is known (after `enqueue` succeeded, not on the tap):
/// `analytics.log(.compressionStarted(…))`. A Core module gets the client through `init`. `log` is synchronous and
/// safe from any thread: Firebase queues events itself.
@DependencyClient
public struct AnalyticsClient: Sendable {
    public var log: @Sendable (_ event: AnalyticsEvent) -> Void
    public var setUserProperty: @Sendable (_ property: AnalyticsUserProperty) -> Void
    /// The user's choice in settings. The build may still not send: Debug only with `-SpacelyAnalytics YES`.
    public var setConsent: @Sendable (_ granted: Bool) -> Void
    /// For the debug menu.
    public var status: @Sendable () -> AnalyticsStatus = { AnalyticsStatus() }
    /// The current status first, then every change.
    public var updates: @Sendable () -> AsyncStream<AnalyticsStatus> = { .finished }
}

extension AnalyticsClient: TestDependencyKey {
    /// Does nothing, unlike other clients: analytics is a side note to most tests, and stubbing it everywhere would
    /// only add noise. A test that checks events uses `AnalyticsRecorder` from TestSupport.
    public static let testValue = AnalyticsClient(
        log: { _ in }, setUserProperty: { _ in }, setConsent: { _ in }, status: { AnalyticsStatus() },
        updates: { .finished })

    /// Nothing is sent; the journal is in memory.
    public static var previewValue: AnalyticsClient { .inMemory() }

    /// For previews and mocks: the debug menu shows the journal, nothing leaves the device.
    public static func inMemory(_ status: AnalyticsStatus = AnalyticsStatus()) -> Self {
        let subject = ValueSubject(status)
        return AnalyticsClient(
            log: { event in subject.update { $0.record(event, at: Date()) } },
            setUserProperty: { property in subject.update { $0.record(property) } },
            setConsent: { granted in subject.update { $0.hasConsent = granted } },
            status: { subject.value },
            updates: { subject.updates() }
        )
    }
}

extension DependencyValues {
    public var analytics: AnalyticsClient {
        get { self[AnalyticsClient.self] }
        set { self[AnalyticsClient.self] = newValue }
    }
}
