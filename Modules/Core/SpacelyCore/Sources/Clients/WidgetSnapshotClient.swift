import Dependencies
import DependenciesMacros
import Foundation

/// Sends the overview totals to widgets (`WidgetSnapshot`). The live implementation (`WidgetData`) stores the snapshot
/// in the App Group container and reloads WidgetKit timelines if anything changed.
@DependencyClient
public struct WidgetSnapshotClient: Sendable {
    public var update: @Sendable (_ snapshot: WidgetSnapshot) async -> Void
}

extension WidgetSnapshotClient: TestDependencyKey {
    public static let testValue = WidgetSnapshotClient()

    public static let previewValue = WidgetSnapshotClient(update: { _ in })
}

extension DependencyValues {
    public var widgetSnapshot: WidgetSnapshotClient {
        get { self[WidgetSnapshotClient.self] }
        set { self[WidgetSnapshotClient.self] = newValue }
    }
}
