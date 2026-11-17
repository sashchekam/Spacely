import SwiftUI

/// Временный экран-заглушка для каркаса навигации (этап 0).
/// Заменяется настоящими экранами на этапе 6.
public struct PlaceholderScreen<Actions: View>: View {
    private let title: LocalizedStringResource
    private let systemImage: String
    private let actions: Actions

    public init(
        _ title: LocalizedStringResource,
        systemImage: String,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.title = title
        self.systemImage = systemImage
        self.actions = actions()
    }

    public var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
            }
        } description: {
            Text("Экран в разработке", bundle: .module)
        } actions: {
            actions
        }
    }
}

#Preview {
    PlaceholderScreen("Настройки", systemImage: "gear") {
        Button("Действие") { }
    }
}
