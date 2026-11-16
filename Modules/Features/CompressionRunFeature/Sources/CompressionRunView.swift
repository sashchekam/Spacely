import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct CompressionRunView: View {
    let store: StoreOf<CompressionRunFeature>

    public init(store: StoreOf<CompressionRunFeature>) {
        self.store = store
    }

    public var body: some View {
        PlaceholderScreen(LocalizedStringResource("Сжатие", bundle: .module), systemImage: "arrow.down.circle") {
            Button {
                store.send(.doneButtonTapped)
            } label: {
                Text("Готово", bundle: .module)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("compressionRun.done")
        }
    }
}

#Preview {
    CompressionRunView(store: Store(initialState: CompressionRunFeature.State()) { CompressionRunFeature() })
}
