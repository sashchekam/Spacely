import SwiftUI

/// Баннер на мягкой подложке: иконка, текст и действия (ссылки акцентным цветом).
public struct InfoBanner<Actions: View>: View {
    private let systemImage: String
    private let message: Text
    private let actions: Actions

    public init(systemImage: String = "info.circle", message: Text, @ViewBuilder actions: () -> Actions) {
        self.systemImage = systemImage
        self.message = message
        self.actions = actions()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                message
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                actions
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

extension InfoBanner where Actions == EmptyView {
    public init(systemImage: String = "info.circle", message: Text) {
        self.init(systemImage: systemImage, message: message) { EmptyView() }
    }
}

#Preview {
    InfoBanner(message: Text("Разрешите полный доступ, чтобы найти всё, что можно сжать")) {
        Button("Открыть настройки") { }
    }
    .padding()
}
