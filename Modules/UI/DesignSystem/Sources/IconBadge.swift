import SwiftUI

/// SF Symbol на мягкой подложке акцентного цвета — иконка карточки или баннера.
public struct IconBadge: View {
    private let systemImage: String
    @ScaledMetric
    private var size: CGFloat

    public init(systemImage: String, size: CGFloat = 36) {
        self.systemImage = systemImage
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    public var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(.tint)
            .frame(width: size, height: size)
            .background(.accentSoft, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

#Preview {
    IconBadge(systemImage: "video")
}
