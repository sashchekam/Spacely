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
                freeableHeader
            } footer: {
                scanStatus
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
        .task { await store.send(.task).finish() }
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

    /// «Можно освободить ≈ X». Полноценный экран по макетам — этап 6.
    private var freeableHeader: some View {
        Group {
            if let summary = store.summary {
                Text(
                    "Можно освободить ≈ \(summary.selected.savedBytes.formatted(.byteCount(style: .file)))",
                    bundle: .module)
            } else {
                Text("Можно освободить ≈ —", bundle: .module)
            }
        }
        .accessibilityIdentifier("overview.freeable")
    }

    @ViewBuilder
    private var scanStatus: some View {
        if let access = store.access, !access.canRead {
            Text("Нет доступа к галерее", bundle: .module)
                .accessibilityIdentifier("overview.noAccess")
        } else if case .scanning(let processed, let total) = store.scanPhase {
            ProgressView(value: Double(processed), total: Double(max(total, 1))) {
                Text("Сканирование: \(processed) из \(total)", bundle: .module)
            }
            .accessibilityIdentifier("overview.scanProgress")
        } else if store.scanPhase == .updating {
            Text("Обновление…", bundle: .module)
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
                if let summary = store.summary?[category], summary.selectedCount > 0 {
                    Text("≈ \(summary.selected.savedBytes.formatted(.byteCount(style: .file)))", bundle: .module)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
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
