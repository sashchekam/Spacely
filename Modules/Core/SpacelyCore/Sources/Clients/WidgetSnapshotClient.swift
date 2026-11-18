import Dependencies
import DependenciesMacros
import Foundation

/// Передаёт виджетам суммы обзора (`WidgetSnapshot`). Живая реализация — `WidgetSnapshotClient.live()`
/// в модуле `WidgetData`: снимок в общем контейнере App Group и перезагрузка таймлайнов WidgetKit,
/// если что-то изменилось.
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
