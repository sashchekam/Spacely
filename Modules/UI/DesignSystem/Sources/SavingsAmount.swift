import SwiftUI

/// The signature savings number: SF Pro Rounded, accent color, `.numericText()` animation while scanning and
/// compressing (a plain crossfade with Reduce Motion).
public struct SavingsAmount: View {
    public enum Style: Sendable {
        /// 56 pt.
        case hero
        /// 64 pt, without "≈": it's a fact.
        case result
        /// 34 pt, without "≈".
        case compact
    }

    private let bytes: Int64?
    private let style: Style
    @ScaledMetric
    private var size: CGFloat
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    /// - Parameter bytes: `nil` shows "—".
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
