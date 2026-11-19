import ComposableArchitecture
import SpacelyCore
import SwiftUI

/// The analytics section of the debug menu.
struct AnalyticsSection: View {
    let status: AnalyticsStatus
    let sendTestEvent: () -> Void

    var body: some View {
        Section {
            LabeledContent {
                if status.isCollecting {
                    Text("Включена", bundle: .module)
                } else {
                    Text("Выключена", bundle: .module)
                }
            } label: {
                Text("Отправка в Firebase", bundle: .module)
            }
            .accessibilityIdentifier("debugMenu.analytics.collecting")
            if let reason {
                reason
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            NavigationLink(state: DebugMenuFeature.Path.State.analytics(AnalyticsJournalFeature.State())) {
                LabeledContent {
                    Text(status.journal.count, format: .number)
                } label: {
                    Text("Журнал", bundle: .module)
                }
            }
            .accessibilityIdentifier("debugMenu.analytics.journal")
            Button(action: sendTestEvent) {
                Text("Отправить тестовое событие", bundle: .module)
            }
            .accessibilityIdentifier("debugMenu.analytics.sendTest")
        } header: {
            Text("Аналитика", bundle: .module)
        }
    }

    /// The first thing that keeps events from Firebase.
    private var reason: Text? {
        if !status.isConfigured {
            Text("Firebase не подключён: в приложении нет GoogleService-Info.plist", bundle: .module)
        } else if !status.isAllowed {
            Text(
                "Debug-сборка отправляет только с -SpacelyAnalytics YES (scripts/sim.sh run --analytics)",
                bundle: .module)
        } else if !status.hasConsent {
            Text("Выключено в настройках приложения", bundle: .module)
        } else {
            nil
        }
    }
}

struct AnalyticsJournalView: View {
    @Bindable
    var store: StoreOf<AnalyticsJournalFeature>

    var body: some View {
        List(store.entries) { entry in
            AnalyticsJournalRow(entry: entry)
        }
        .overlay {
            if store.entries.isEmpty {
                if store.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView {
                        Label {
                            Text("Событий пока нет", bundle: .module)
                        } icon: {
                            Image(systemName: "chart.bar")
                        }
                    }
                } else {
                    ContentUnavailableView.search(text: store.query)
                }
            }
        }
        .searchable(text: $store.query)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .textSelection(.enabled)
        .navigationTitle(Text("Аналитика", bundle: .module))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AnalyticsJournalRow: View {
    let entry: AnalyticsJournalEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(verbatim: entry.event.name)
                    .font(.body.monospaced())
                    .accessibilityIdentifier("analytics.event.\(entry.event.name)")
                if !entry.isSent {
                    Image(systemName: "icloud.slash")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Не отправлено", bundle: .module))
                }
                Spacer()
                Text(entry.date, format: .dateTime.hour().minute().second())
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ForEach(parameters, id: \.self) { parameter in
                Text(verbatim: parameter)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// `debug_number: 1`, sorted by name.
    private var parameters: [String] {
        entry.event.parameters.map { "\($0.key.name): \($0.value)" }.sorted()
    }
}
