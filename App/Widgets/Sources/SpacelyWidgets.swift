import SwiftUI
import WidgetKit

/// Widgets don't scan the library: totals come from the app as a snapshot (`WidgetSnapshotStore` in the App Group
/// container), taps open the app via `AppLink`.
@main
struct SpacelyWidgets: WidgetBundle {
    var body: some Widget {
        SavingsWidget()
    }
}
