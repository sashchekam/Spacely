import SwiftUI
import WidgetKit

/// Виджеты Spacely для домашнего экрана. Галерею они не сканируют: суммы приходят снимком от приложения
/// (`WidgetSnapshotStore` в общем контейнере App Group), касания открывают приложение ссылками `AppLink`.
@main
struct SpacelyWidgets: WidgetBundle {
    var body: some Widget {
        SavingsWidget()
    }
}
