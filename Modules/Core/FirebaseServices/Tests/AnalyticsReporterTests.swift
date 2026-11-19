import Dependencies
import Foundation
import Testing

@testable import FirebaseServices
@testable import SpacelyCore

struct AnalyticsReporterTests {
    private let event = AnalyticsEvent.debugTest(number: 1)

    @Test func nothingIsSentBeforeConsent() {
        let sink = FakeSink()
        let reporter = AnalyticsReporter(sink: sink, isAllowed: true)
        reporter.log(event)
        #expect(sink.calls.isEmpty)
        #expect(reporter.status.journal.map(\.isSent) == [false])
    }

    @Test func consentStartsCollection() {
        let sink = FakeSink()
        let reporter = AnalyticsReporter(sink: sink, isAllowed: true)
        reporter.setConsent(true)
        reporter.log(event)
        #expect(sink.calls == [.collection(true), .event("debug_test")])
        #expect(reporter.status.journal.map(\.isSent) == [true])

        reporter.setConsent(false)
        reporter.log(event)
        #expect(sink.calls.suffix(1) == [.collection(false)])
        #expect(reporter.status.journal.map(\.isSent) == [false, true])
    }

    /// A Debug build without `-SpacelyAnalytics YES`: collection left on by an earlier run is turned off at once.
    @Test func disallowedBuildNeverSends() {
        let sink = FakeSink()
        let reporter = AnalyticsReporter(sink: sink, isAllowed: false)
        reporter.setConsent(true)
        reporter.log(event)
        reporter.setUserProperty(.debugTest)
        #expect(sink.calls == [.collection(false), .collection(false)])
        #expect(reporter.status.journal.count == 1)
        #expect(reporter.status.userProperties == ["debug_property": "on"])
    }

    /// Properties set before consent (at launch) reach Firebase once collection starts.
    @Test func userPropertiesWaitForCollection() {
        let sink = FakeSink()
        let reporter = AnalyticsReporter(sink: sink, isAllowed: true)
        reporter.setUserProperty(.debugTest)
        #expect(sink.calls.isEmpty)
        reporter.setConsent(true)
        #expect(sink.calls == [.collection(true), .property("debug_property", "on")])
        reporter.setUserProperty(.debugTest)
        #expect(sink.calls.last == .property("debug_property", "on"))
        #expect(sink.calls.count == 3)
    }

    @Test func withoutFirebaseOnlyTheJournal() {
        let reporter = AnalyticsReporter(sink: nil, isAllowed: true)
        reporter.setConsent(true)
        reporter.log(event)
        #expect(!reporter.status.isConfigured)
        #expect(reporter.status.journal.map(\.isSent) == [false])
    }

    @Test func clientFollowsReporter() async {
        let reporter = AnalyticsReporter(sink: FakeSink(), isAllowed: true, now: { Date(timeIntervalSince1970: 0) })
        let client = AnalyticsClient.live(reporter: reporter)
        var updates = client.updates().makeAsyncIterator()
        #expect(await updates.next()?.hasConsent == false)
        client.setConsent(true)
        #expect(await updates.next()?.hasConsent == true)
        client.log(event)
        #expect(await updates.next()?.journal.first?.date == Date(timeIntervalSince1970: 0))
        #expect(client.status() == reporter.status)
    }
}

extension AnalyticsUserProperty {
    fileprivate static let debugTest = AnalyticsUserProperty("debug_property", "on")
}

final class FakeSink: AnalyticsSink {
    enum Call: Equatable {
        case event(String)
        case property(String, String?)
        case collection(Bool)
    }

    private let recorded = LockIsolated<[Call]>([])

    var calls: [Call] { recorded.value }

    func log(_ event: AnalyticsEvent) {
        recorded.withValue { $0.append(.event(event.name)) }
    }

    func setUserProperty(_ value: String?, forName name: String) {
        recorded.withValue { $0.append(.property(name, value)) }
    }

    func setCollectionEnabled(_ enabled: Bool) {
        recorded.withValue { $0.append(.collection(enabled)) }
    }
}
