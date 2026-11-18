import SwiftUI

public struct CategoryCard: View {
    private let title: Text
    private let systemImage: String
    private let amount: String?
    private let detail: String
    private let isLoading: Bool

    /// - Parameters:
    ///   - amount: `nil` when there's nothing to free (the line is hidden).
    ///   - isLoading: totals are still being computed: shimmering placeholders of the same height replace the amount
    ///     and `detail`, which is only read by VoiceOver.
    public init(title: Text, systemImage: String, amount: String?, detail: String, isLoading: Bool = false) {
        self.title = title
        self.systemImage = systemImage
        self.amount = amount
        self.detail = detail
        self.isLoading = isLoading
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            IconBadge(systemImage: systemImage)
                .padding(.bottom, 8)
            title
                .font(.headline)
                .foregroundStyle(.primary)
            // ZStack: while the placeholder turns into the amount, both overlap instead of stacking.
            ZStack(alignment: .topLeading) {
                if isLoading {
                    placeholder
                        .transition(.loadedContentOut)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        if let amount {
                            Text(amount)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.tint)
                                .monospacedDigit()
                        }
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .transition(.loadedContentIn)
                }
            }
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .card(padding: 14, cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// Same height as the real lines, so the card doesn't resize when totals are ready.
    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "≈ 000,0 МБ")
                .font(.subheadline.weight(.semibold))
            Text(verbatim: "00 файлов")
                .font(.footnote)
        }
        .redacted(reason: .placeholder)
        .shimmering()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(detail))
    }
}

#Preview {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
        CategoryCard(title: Text("Видео"), systemImage: "video", amount: "≈ 6,9 ГБ", detail: "47 файлов")
        CategoryCard(title: Text("Фото"), systemImage: "photo", amount: nil, detail: "Нечего сжимать")
        CategoryCard(
            title: Text("Скриншоты"), systemImage: "camera.viewfinder", amount: nil, detail: "Считаем…", isLoading: true
        )
    }
    .padding()
    .background(.screenBackground)
}
