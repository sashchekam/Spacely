import Foundation
import SpacelyCore
import os

/// Where events go: Firebase in the app, a fake in tests.
public protocol AnalyticsSink: Sendable {
    func log(_ event: AnalyticsEvent)
    /// `nil` removes the property.
    func setUserProperty(_ value: String?, forName name: String)
    /// Firebase keeps the value between launches.
    func setCollectionEnabled(_ enabled: Bool)
}

/// Analytics of the process. One instance, created in `AppDependencies`.
///
/// Every event goes to the journal (the debug menu) and the log, and to Firebase only while collecting: the build
/// allows it and the user agreed. Events before the consent is known (`setConsent`, at launch) aren't sent. User
/// properties are kept and sent once collection starts.
public final class AnalyticsReporter: Sendable {
    private let sink: (any AnalyticsSink)?
    private let subject: ValueSubject<AnalyticsStatus>
    private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - sink: `nil` without a backend (no `GoogleService-Info.plist`): the journal and the log only.
    ///   - isAllowed: The build may send: Release, or Debug with `-SpacelyAnalytics YES`.
    public init(sink: (any AnalyticsSink)?, isAllowed: Bool, now: @escaping @Sendable () -> Date = Date.init) {
        self.sink = sink
        self.now = now
        subject = ValueSubject(AnalyticsStatus(isConfigured: sink != nil, isAllowed: isAllowed))
        // Collection persists from an earlier launch, e.g. a Debug run with `-SpacelyAnalytics YES`.
        if !isAllowed {
            sink?.setCollectionEnabled(false)
        }
    }

    public var status: AnalyticsStatus { subject.value }

    public func updates() -> AsyncStream<AnalyticsStatus> {
        subject.updates()
    }

    public func log(_ event: AnalyticsEvent) {
        let date = now()
        let isSent = subject.update { status in
            status.record(event, at: date)
            return status.isCollecting
        }
        if isSent {
            sink?.log(event)
        }
        Logger.analytics.debug(
            "\(event.name, privacy: .public) \(isSent ? "sent" : "not sent", privacy: .public): \(event.logDescription, privacy: .public)"
        )
    }

    public func setUserProperty(_ property: AnalyticsUserProperty) {
        let isCollecting = subject.update { status in
            status.record(property)
            return status.isCollecting
        }
        if isCollecting {
            sink?.setUserProperty(property.value, forName: property.name)
        }
    }

    /// Applied to Firebase on every call, the first one at launch included: its own flag persists between launches.
    public func setConsent(_ granted: Bool) {
        let (wasCollecting, status) = subject.update { status in
            let wasCollecting = status.isCollecting
            status.hasConsent = granted
            return (wasCollecting, status)
        }
        Logger.analytics.notice(
            "Consent: \(granted, privacy: .public), collecting: \(status.isCollecting, privacy: .public)")
        guard let sink else { return }
        sink.setCollectionEnabled(status.isCollecting)
        if status.isCollecting, !wasCollecting {
            for (name, value) in status.userProperties.sorted(by: { $0.key < $1.key }) {
                sink.setUserProperty(value, forName: name)
            }
        }
    }
}

extension AnalyticsClient {
    public static func live(reporter: AnalyticsReporter) -> Self {
        AnalyticsClient(
            log: { reporter.log($0) },
            setUserProperty: { reporter.setUserProperty($0) },
            setConsent: { reporter.setConsent($0) },
            status: { reporter.status },
            updates: { reporter.updates() }
        )
    }
}

extension AnalyticsEvent {
    /// `debug_number=1 debug_text=Spacely`: names sorted, values as Firebase gets them.
    fileprivate var logDescription: String {
        parameters.map { "\($0.key.name)=\($0.value)" }.sorted().joined(separator: " ")
    }
}
