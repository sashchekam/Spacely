import SwiftUI

/// Карточка категории на обзоре: иконка, название, «≈ 6,9 ГБ», «47 файлов».
public struct CategoryCard: View {
    private let title: Text
    private let systemImage: String
    private let amount: String?
    private let detail: String

    /// - Parameters:
    ///   - amount: «≈ 6,9 ГБ»; `nil` — нечего освобождать (строка не показывается).
    ///   - detail: «47 файлов» или пояснение.
    public init(title: Text, systemImage: String, amount: String?, detail: String) {
        self.title = title
        self.systemImage = systemImage
        self.amount = amount
        self.detail = detail
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            IconBadge(systemImage: systemImage)
                .padding(.bottom, 8)
            title
                .font(.headline)
                .foregroundStyle(.primary)
            if let amount {
                Text(amount)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                    .monospacedDigit()
            }
            Text(detail)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        .card(padding: 14, cornerRadius: 18)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

#Preview {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
        CategoryCard(title: Text("Видео"), systemImage: "video", amount: "≈ 6,9 ГБ", detail: "47 файлов")
        CategoryCard(title: Text("Фото"), systemImage: "photo", amount: nil, detail: "Нечего сжимать")
    }
    .padding()
    .background(.screenBackground)
}
