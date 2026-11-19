import Foundation

/// What analytics does in this process, for the debug menu.
public struct AnalyticsStatus: Equatable, Sendable {
    /// `GoogleService-Info.plist` is in the bundle.
    public var isConfigured: Bool
    /// The build may send: always in Release, with `-SpacelyAnalytics YES` in Debug, never with mocks.
    public var isAllowed: Bool
    /// The user's choice in settings (`UserSettings.sharesAnalytics`).
    public var hasConsent: Bool
    /// Newest first, at most `AnalyticsStatus.journalLimit`.
    public var journal: [AnalyticsJournalEntry]
    public var userProperties: [String: String]

    public static let journalLimit = 100

    public init(
        isConfigured: Bool = false, isAllowed: Bool = false, hasConsent: Bool = false,
        journal: [AnalyticsJournalEntry] = [], userProperties: [String: String] = [:]
    ) {
        self.isConfigured = isConfigured
        self.isAllowed = isAllowed
        self.hasConsent = hasConsent
        self.journal = journal
        self.userProperties = userProperties
    }

    /// Events reach Firebase.
    public var isCollecting: Bool { isConfigured && isAllowed && hasConsent }

    /// Every event, sent or not, gets an entry.
    public mutating func record(_ event: AnalyticsEvent, at date: Date) {
        let id = (journal.first?.id ?? 0) + 1
        journal.insert(AnalyticsJournalEntry(id: id, date: date, event: event, isSent: isCollecting), at: 0)
        if journal.count > Self.journalLimit {
            journal.removeLast(journal.count - Self.journalLimit)
        }
    }

    public mutating func record(_ property: AnalyticsUserProperty) {
        userProperties[property.name] = property.value
    }
}

public struct AnalyticsJournalEntry: Identifiable, Equatable, Sendable {
    /// Counts from 1 in the process.
    public let id: Int
    public let date: Date
    public let event: AnalyticsEvent
    /// Collection was on: the event went to Firebase.
    public let isSent: Bool

    public init(id: Int, date: Date, event: AnalyticsEvent, isSent: Bool) {
        self.id = id
        self.date = date
        self.event = event
        self.isSent = isSent
    }
}
