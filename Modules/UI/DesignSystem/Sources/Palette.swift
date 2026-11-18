import SwiftUI
import UIKit

extension Color {
    /// `AccentColor` in the app catalog has dark and high-contrast variants.
    public static var accentSoft: Color { .accentColor.opacity(0.14) }

    public static var screenBackground: Color { Color(uiColor: .systemGroupedBackground) }

    public static var cardBackground: Color { Color(uiColor: .secondarySystemGroupedBackground) }
}

extension ShapeStyle where Self == Color {
    public static var accentSoft: Color { Color.accentSoft }
    public static var cardBackground: Color { Color.cardBackground }
    public static var screenBackground: Color { Color.screenBackground }
}

extension View {
    public func card(padding: CGFloat = 16, cornerRadius: CGFloat = 20) -> some View {
        self
            .padding(padding)
            .background(.cardBackground, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension EnvironmentValues {
    /// iPad: the setup panel in the right column has its own Compress button, so the list needs neither a second button
    /// nor the ↩ shortcut.
    @Entry
    public var isCompressionPanelVisible = false
}
