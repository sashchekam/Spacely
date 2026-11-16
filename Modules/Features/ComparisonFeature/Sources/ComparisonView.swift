import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct ComparisonView: View {
    let store: StoreOf<ComparisonFeature>

    public init(store: StoreOf<ComparisonFeature>) {
        self.store = store
    }

    public var body: some View {
        PlaceholderScreen(LocalizedStringResource("Сравнение", bundle: .module), systemImage: "rectangle.split.2x1")
            .navigationTitle(Text("Сравнение", bundle: .module))
    }
}

#Preview {
    NavigationStack {
        ComparisonView(store: Store(initialState: ComparisonFeature.State(itemID: "sample")) { ComparisonFeature() })
    }
}
