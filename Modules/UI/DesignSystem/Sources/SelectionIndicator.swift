import SwiftUI

/// Кружок выбора на превью: акцентный с галочкой или пустой с белой обводкой.
public struct SelectionIndicator: View {
    private let isSelected: Bool
    @ScaledMetric(relativeTo: .body)
    private var size: CGFloat = 24

    public init(isSelected: Bool) {
        self.isSelected = isSelected
    }

    public var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.black.opacity(0.15)))
            Circle()
                .strokeBorder(.white, lineWidth: 2)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.45, weight: .bold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.2), radius: 1)
        .accessibilityHidden(true)
    }
}

/// Подпись поверх превью: «1,2 ГБ → ≈ 180 МБ», «Не стоит сжимать» — или значок, если ячейка узкая.
public struct ThumbnailBadge: View {
    private let text: Text

    public init(_ text: String) {
        self.text = Text(text)
    }

    /// Значок вместо подписи (узкая ячейка). Описание для VoiceOver даёт сама ячейка.
    public init(systemImage: String) {
        // Картинка внутри `Text` — та же высота строки, что у подписи.
        self.text = Text(Image(systemName: systemImage))
    }

    public var body: some View {
        text
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.black.opacity(0.6), in: Capsule())
    }
}

#Preview {
    HStack {
        SelectionIndicator(isSelected: true)
        SelectionIndicator(isSelected: false)
        ThumbnailBadge("1,2 ГБ → ≈ 180 МБ")
        ThumbnailBadge("≈ −1 ГБ")
        ThumbnailBadge(systemImage: "slowmo")
    }
    .padding()
    .background(.gray)
}
