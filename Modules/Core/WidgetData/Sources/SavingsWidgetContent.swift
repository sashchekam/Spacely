import Foundation
import SpacelyCore

public enum SavingsWidgetContent: Equatable, Sendable {
    /// The app hasn't been opened or hasn't asked for library access yet. A tap opens onboarding.
    case welcome
    /// A tap opens the overview with the "Open Settings" placeholder.
    case noAccess
    /// `staleSince` is the snapshot date if it's older than `staleInterval`: the app hasn't been opened for a while,
    /// and the widget shows which day the number is from.
    case summary(WidgetSnapshot, staleSince: Date?)

    /// The library may have changed noticeably by then, and the widget doesn't scan it.
    public static let staleInterval: TimeInterval = 7 * 24 * 60 * 60

    public init(record: WidgetSnapshotStore.Record?, now: Date) {
        guard let record else {
            self = .welcome
            return
        }
        switch record.snapshot.access {
        case .notDetermined:
            self = .welcome
        case .denied, .restricted:
            self = .noAccess
        case .full, .limited:
            let isStale = now.timeIntervalSince(record.date) >= Self.staleInterval
            self = .summary(record.snapshot, staleSince: isStale ? record.date : nil)
        }
    }
}
