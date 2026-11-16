import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct CompressionSetupView: View {
    let store: StoreOf<CompressionSetupFeature>

    public init(store: StoreOf<CompressionSetupFeature>) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            PlaceholderScreen(
                LocalizedStringResource("Настройки сжатия", bundle: .module), systemImage: "slider.horizontal.3"
            ) {
                Button {
                    store.send(.startButtonTapped)
                } label: {
                    Text("Сжать", bundle: .module)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("compressionSetup.start")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        store.send(.cancelButtonTapped)
                    } label: {
                        Text("Отмена", bundle: .module)
                    }
                    .accessibilityIdentifier("compressionSetup.cancel")
                }
            }
        }
    }
}

#Preview {
    CompressionSetupView(
        store: Store(initialState: CompressionSetupFeature.State(category: .videos)) { CompressionSetupFeature() })
}
