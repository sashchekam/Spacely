import SwiftUI

extension View {
    /// Блик, пробегающий по содержимому слева направо: заглушки данных, которые ещё считаются
    /// (`.redacted(reason: .placeholder)`), и заполненная часть полосы прогресса. Блик виден только поверх
    /// непрозрачных пикселей содержимого. С «Уменьшением движения» блика нет.
    public func shimmering(_ isActive: Bool = true) -> some View {
        modifier(ShimmerModifier(isActive: isActive))
    }
}

extension AnyTransition {
    /// Заглушка или индикатор загрузки уходят быстро…
    public static var loadedContentOut: AnyTransition {
        .asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.15)))
    }

    /// …а данные проявляются следом, чуть поднимаясь, — без момента, когда видны обе версии.
    public static var loadedContentIn: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 6)).animation(.easeOut(duration: 0.35).delay(0.12)),
            removal: .opacity.animation(.easeOut(duration: 0.15))
        )
    }
}

private struct ShimmerModifier: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    func body(content: Content) -> some View {
        if isActive, !reduceMotion {
            content
                .overlay {
                    TimelineView(.animation) { context in
                        GeometryReader { proxy in
                            let width = proxy.size.width
                            let band = max(width * 0.5, 60)
                            LinearGradient(
                                colors: [.white.opacity(0), .white.opacity(0.45), .white.opacity(0)],
                                startPoint: .leading, endPoint: .trailing
                            )
                            .frame(width: band)
                            .offset(x: -band + (width + band) * Self.progress(at: context.date))
                        }
                    }
                    .mask { content }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
        } else {
            content
        }
    }

    /// Блик идёт 1,1 с, затем 0,5 с пауза.
    private static let sweep: Double = 1.1
    private static let period: Double = 1.6

    /// Положение блика 0…1 (за пределами — блик за краем).
    static func progress(at date: Date) -> CGFloat {
        let time = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
        let linear = min(time / sweep, 1)
        // easeInOut: блик разгоняется и тормозит у краёв.
        return linear * linear * (3 - 2 * linear)
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 6) {
        Text(verbatim: "≈ 237,5 МБ")
            .font(.subheadline.weight(.semibold))
        Text(verbatim: "15 файлов")
            .font(.footnote)
    }
    .redacted(reason: .placeholder)
    .shimmering()
    .padding(40)
}
