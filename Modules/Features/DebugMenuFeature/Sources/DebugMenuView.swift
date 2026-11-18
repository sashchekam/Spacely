import ComposableArchitecture
import SpacelyCore
import SwiftUI

public struct DebugMenuView: View {
    let store: StoreOf<DebugMenuFeature>

    public init(store: StoreOf<DebugMenuFeature>) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                buildSection
            }
            // Long press copies a value, e.g. the commit for a bug report.
            .textSelection(.enabled)
            .navigationTitle(Text("Отладка", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        store.send(.closeButtonTapped)
                    } label: {
                        Label {
                            Text("Закрыть", bundle: .module)
                        } icon: {
                            Image(systemName: "xmark")
                        }
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("debugMenu.close")
                }
            }
        }
    }

    private var build: BuildInfo { store.build }

    private var buildSection: some View {
        Section {
            row("version", Text("Версия", bundle: .module)) {
                Text(verbatim: "\(build.version) (\(build.build))")
            }
            row("configuration", Text("Конфигурация", bundle: .module)) {
                Text(verbatim: build.configuration ?? "—")
            }
            row("commit", Text("Коммит", bundle: .module)) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: build.commit ?? "—")
                        .monospaced()
                    if build.hasLocalChanges {
                        Text("и незакоммиченные изменения", bundle: .module)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }
            if let branch = build.branch {
                row("branch", Text("Ветка", bundle: .module)) {
                    Text(verbatim: branch)
                }
            }
            row("date", Text("Дата сборки", bundle: .module)) {
                if let date = build.date {
                    Text(date, format: .dateTime.day().month().year().hour().minute())
                } else {
                    Text(verbatim: "—")
                }
            }
            row("bundleID", Text("Идентификатор", bundle: .module)) {
                Text(verbatim: build.bundleID)
            }
            row("xcode", Text(verbatim: "Xcode")) {
                Text(verbatim: build.xcode ?? "—")
            }
            row("sdk", Text(verbatim: "SDK")) {
                Text(verbatim: build.sdk ?? "—")
            }
            row("minimumOS", Text("Минимальная iOS", bundle: .module)) {
                Text(verbatim: build.minimumOS ?? "—")
            }
        } header: {
            Text("Сборка", bundle: .module)
        }
    }

    private func row(_ id: String, _ title: Text, @ViewBuilder value: () -> some View) -> some View {
        LabeledContent {
            value()
        } label: {
            title
        }
        .accessibilityIdentifier("debugMenu.\(id)")
    }
}

#Preview {
    DebugMenuView(
        store: Store(initialState: DebugMenuFeature.State()) {
            DebugMenuFeature()
        } withDependencies: {
            $0.context = .preview
        })
}
