import ComposableArchitecture
import DesignSystem
import SwiftUI

public struct MediaBrowserView: View {
    let store: StoreOf<MediaBrowserFeature>

    public init(store: StoreOf<MediaBrowserFeature>) {
        self.store = store
    }

    public var body: some View {
        PlaceholderScreen(store.category.title, systemImage: store.category.systemImage) {
            Button {
                store.send(.itemTapped(id: "sample"))
            } label: {
                Text("Открыть пример", bundle: .module)
            }
            .accessibilityIdentifier("browser.sampleItem")
        }
        .navigationTitle(Text(store.category.title))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    store.send(.compressButtonTapped)
                } label: {
                    Text("Сжать", bundle: .module)
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("browser.compress")
            }
        }
    }
}

#Preview {
    NavigationStack {
        MediaBrowserView(
            store: Store(initialState: MediaBrowserFeature.State(category: .videos)) { MediaBrowserFeature() })
    }
}
