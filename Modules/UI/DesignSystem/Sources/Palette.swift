import SwiftUI
import UIKit

extension Color {
    /// Мягкая подложка акцентного цвета: иконки карточек, баннеры, кольцо «Готово».
    /// Акцентный цвет (`AccentColor` в каталоге приложения) — с вариантами для тёмной темы и высокого контраста.
    public static var accentSoft: Color { .accentColor.opacity(0.14) }

    /// Фон экранов в стиле сгруппированных списков.
    public static var screenBackground: Color { Color(uiColor: .systemGroupedBackground) }

    /// Фон карточек поверх `screenBackground`.
    public static var cardBackground: Color { Color(uiColor: .secondarySystemGroupedBackground) }
}

extension ShapeStyle where Self == Color {
    public static var accentSoft: Color { Color.accentSoft }
    public static var cardBackground: Color { Color.cardBackground }
    public static var screenBackground: Color { Color.screenBackground }
}

extension View {
    /// Карточка: подложка `cardBackground` со скруглением как у системных (continuous corners).
    public func card(padding: CGFloat = 16, cornerRadius: CGFloat = 20) -> some View {
        self
            .padding(padding)
            .background(.cardBackground, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension EnvironmentValues {
    /// iPad: рядом со списком в правой колонке открыта шторка сжатия со своей кнопкой «Сжать» —
    /// списку не нужна вторая кнопка и сочетание ↩.
    @Entry
    public var isCompressionPanelVisible = false
}
