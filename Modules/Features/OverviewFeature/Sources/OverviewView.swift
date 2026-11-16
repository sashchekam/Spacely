import ComposableArchitecture
import DesignSystem
import SpacelyCore
import SwiftUI

public struct OverviewView: View {
    let store: StoreOf<OverviewFeature>

    public init(store: StoreOf<OverviewFeature>) {
        self.store = store
    }

    public var body: some View {
        List {
            Section {
                ForEach(MediaCategory.allCases, id: \.self) { category in
                    row(category)
                }
            } header: {
                Text("Можно освободить ≈ —", bundle: .module)
            }

            Section {
                Button {
                    store.send(.pickManuallyButtonTapped)
                } label: {
                    Label {
                        Text("Выбрать вручную", bundle: .module)
                    } icon: {
                        Image(systemName: "photo.on.rectangle")
                    }
                }
                .accessibilityIdentifier("overview.pickManually")
            }
        }
        .navigationTitle(Text("Spacely", bundle: .module))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    store.send(.settingsButtonTapped)
                } label: {
                    Label {
                        Text("Настройки", bundle: .module)
                    } icon: {
                        Image(systemName: "gearshape")
                    }
                }
                .accessibilityIdentifier("overview.settings")
            }
        }
    }

    private func row(_ category: MediaCategory) -> some View {
        Button {
            store.send(.categoryTapped(category))
        } label: {
            HStack {
                Label {
                    Text(category.title)
                } icon: {
                    Image(systemName: category.systemImage)
                }
                Spacer()
                if store.selection == .category(category) {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
        }
        .accessibilityIdentifier("overview.category.\(category.rawValue)")
    }
}

#Preview {
    NavigationStack {
        OverviewView(store: Store(initialState: OverviewFeature.State()) { OverviewFeature() })
    }
}
