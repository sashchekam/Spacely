import Dependencies
import Foundation
import Testing

@testable import SpacelyCore

struct AnalyticsEventTests {
    @Test func catalogEventsAreValid() {
        #expect(AnalyticsEvent.debugTest(number: 1).problems.isEmpty)
    }

    @Test func nilParametersAreLeftOut() {
        let event = AnalyticsEvent("compression_finished", [.fileCount: 3, .error: String?.none])
        #expect(event.parameters == [.fileCount: .integer(3)])
    }

    @Test func valuesConvertAsFirebaseTakesThem() {
        #expect(MediaCategory.largeVideos.analyticsValue == .string("large-videos"))
        #expect(CompressionPreset.highQuality.analyticsValue == .string("high-quality"))
        #expect(true.analyticsValue == .integer(1))
        #expect(Int64(5_000_000_000).analyticsValue == .integer(5_000_000_000))
        #expect(Duration.milliseconds(12_345).analyticsValue == .decimal(12.3))
        #expect(Duration.seconds(2).analyticsValue == .decimal(2))
    }

    @Test(arguments: [
        ("", "empty"),
        ("1st_event", "starts with a digit"),
        ("compression-finished", "a hyphen"),
        ("сжатие", "not Latin"),
        ("firebase_event", "a reserved prefix"),
        ("ga_event", "a reserved prefix"),
        (String(repeating: "a", count: 41), "too long"),
        ("session_start", "a reserved name"),
    ])
    func invalidNamesAreReported(name: String, reason: String) {
        withKnownIssue("\(reason)") {
            _ = AnalyticsEvent(name)
        }
    }

    @Test func invalidParametersAreReported() {
        withKnownIssue {
            _ = AnalyticsEvent("compression_finished", [AnalyticsParameter("bytes-saved"): 1])
        }
        withKnownIssue {
            _ = AnalyticsEvent("compression_finished", [.error: String(repeating: "x", count: 101)])
        }
        withKnownIssue {
            let parameters = Dictionary(uniqueKeysWithValues: (0...25).map { (AnalyticsParameter("p\($0)"), $0) })
            _ = AnalyticsEvent("compression_finished", parameters)
        }
    }

    @Test func userPropertyLimits() {
        #expect(AnalyticsUserProperty("library_access", "full").problems.isEmpty)
        #expect(AnalyticsUserProperty("library_access", nil).value == nil)
        withKnownIssue {
            _ = AnalyticsUserProperty(String(repeating: "a", count: 25), "full")
        }
        withKnownIssue {
            _ = AnalyticsUserProperty("library_access", String(repeating: "x", count: 37))
        }
        withKnownIssue {
            _ = AnalyticsUserProperty("user_id", "1")
        }
    }

    /// Every parameter of the shared vocabulary is a valid Firebase name.
    @Test func vocabularyNamesAreValid() {
        let parameters: [AnalyticsParameter] = [
            .category, .mediaKind, .preset, .saveMode, .videoCodec, .fileCount, .failedCount, .bytesBefore,
            .bytesAfter, .bytesSaved, .durationSeconds, .error,
        ]
        for parameter in parameters {
            #expect(AnalyticsNaming.problem(with: parameter.name, maxLength: 40) == nil, "\(parameter.name)")
        }
        #expect(Set(parameters.map(\.name)).count == parameters.count)
    }
}

struct AnalyticsStatusTests {
    @Test func journalKeepsNewestEntries() {
        var status = AnalyticsStatus(isConfigured: true, isAllowed: true, hasConsent: true)
        for number in 1...(AnalyticsStatus.journalLimit + 5) {
            status.record(.debugTest(number: number), at: Date())
        }
        #expect(status.journal.count == AnalyticsStatus.journalLimit)
        #expect(status.journal.first?.event == .debugTest(number: AnalyticsStatus.journalLimit + 5))
        #expect(status.journal.first?.id == AnalyticsStatus.journalLimit + 5)
        #expect(status.journal.allSatisfy { $0.isSent })
    }

    @Test(arguments: [
        (true, true, false), (true, false, true), (false, true, true),
    ])
    func sendsOnlyWithAllThree(isConfigured: Bool, isAllowed: Bool, hasConsent: Bool) {
        var status = AnalyticsStatus(isConfigured: isConfigured, isAllowed: isAllowed, hasConsent: hasConsent)
        #expect(!status.isCollecting)
        status.record(.debugTest(number: 1), at: Date())
        #expect(status.journal.first?.isSent == false)
    }

    @Test func inMemoryClientKeepsJournalAndConsent() async {
        let client = AnalyticsClient.inMemory()
        client.setConsent(true)
        client.log(.debugTest(number: 1))
        client.setUserProperty(AnalyticsUserProperty("library_access", "full"))
        let status = client.status()
        #expect(status.hasConsent)
        #expect(status.journal.map(\.event) == [.debugTest(number: 1)])
        #expect(status.userProperties == ["library_access": "full"])
        var updates = client.updates().makeAsyncIterator()
        #expect(await updates.next() == status)
    }
}
