import SwiftUI

/// Крупная цифра экономии «≈ 8,4 ГБ» — фирменный элемент: SF Pro Rounded, акцентный цвет,
/// анимация `.numericText()` при сканировании и сжатии (с «Уменьшением движения» — плавная смена).
public struct SavingsAmount: View {
    public enum Style: Sendable {
        /// Обзор: 56 pt.
        case hero
        /// Результат сжатия: 64 pt, без «≈» — это факт.
        case result
        /// Статистика в настройках: 34 pt, без «≈».
        case compact
    }

    private let bytes: Int64?
    private let style: Style
    @ScaledMetric
    private var size: CGFloat
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    /// - Parameter bytes: `nil` — значения ещё нет, показывается «—».
    public init(_ bytes: Int64?, style: Style = .hero) {
        self.bytes = bytes
        self.style = style
        let base: CGFloat =
            switch style {
            case .hero: 56
            case .result: 64
            case .compact: 34
            }
        _size = ScaledMetric(wrappedValue: base, relativeTo: .largeTitle)
    }

    public var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.tint)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(bytes ?? 0)))
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy, value: bytes)
    }

    private var text: String {
        guard let bytes else { return "—" }
        let formatted = bytes.formatted(.byteCount(style: .file))
        return style == .hero ? String(localized: "≈ \(formatted)", bundle: .module) : formatted
    }
}

#Preview {
    VStack {
        SavingsAmount(8_400_000_000)
        SavingsAmount(nil)
        SavingsAmount(6_100_000_000, style: .result)
        SavingsAmount(23_600_000_000, style: .compact)
    }
    .tint(.teal)
}
