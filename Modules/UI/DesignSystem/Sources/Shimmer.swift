import SwiftUI

extension View {
    /// A highlight sweeping left to right over content: placeholders of data still being computed (`.redacted(reason:
    /// .placeholder)`) and the filled part of a progress bar. Only visible over opaque pixels. Disabled with Reduce
    /// Motion.
    public func shimmering(_ isActive: Bool = true) -> some View {
        modifier(ShimmerModifier(isActive: isActive))
    }
}

extension AnyTransition {
    /// The placeholder or loading indicator leaves quickly…
    public static var loadedContentOut: AnyTransition {
        .asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.15)))
    }

    /// …and the data follows, rising slightly, with no moment when both are visible.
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

    /// Followed by a 0.5 s pause.
    private static let sweep: Double = 1.1
    private static let period: Double = 1.6

    /// Outside 0…1 the highlight is past the edge.
    static func progress(at date: Date) -> CGFloat {
        let time = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
        let linear = min(time / sweep, 1)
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
