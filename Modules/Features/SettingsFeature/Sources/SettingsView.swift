import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct SettingsView: View {
    let store: StoreOf<SettingsFeature>

    public init(store: StoreOf<SettingsFeature>) {
        self.store = store
    }

    public var body: some View {
        PlaceholderScreen(LocalizedStringResource("Настройки", bundle: .module), systemImage: "gearshape")
            .navigationTitle(Text("Настройки", bundle: .module))
    }
}

#Preview {
    NavigationStack {
        SettingsView(store: Store(initialState: SettingsFeature.State()) { SettingsFeature() })
    }
}
