import SwiftUI

/// The Spacely mark on a launch-colored tile (like the app icon) "compressing" a photo: the original-size silhouette
/// and arrows converge on the photo and back. Indicates long library work, i.e. the first-launch analysis. Static with
/// Reduce Motion.
public struct AnalyzingMark: View {
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    public init() { }

    public var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                RoundedRectangle(cornerRadius: side * Self.cornerRatio, style: .continuous)
                    .fill(Color.launchBackground)
                    .overlay {
                        SpacelyMark(compression: reduceMotion ? 0 : Self.compression(at: context.date))
                            .padding(side * Self.markInset)
                    }
                    .frame(width: side, height: side)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// Seconds.
    static let period: Double = 2.4
    /// At 1 the silhouette and arrows disappear entirely, but they must stay visible.
    static let depth: CGFloat = 0.6

    /// Smoothly 0 → `depth` → 0 over a period.
    static func compression(at date: Date) -> CGFloat {
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
        return depth * (1 - cos(2 * .pi * phase)) / 2
    }

    /// Corner radius and margin match the icon (`scripts/app-icon.sh`): the mark's visible area is 120…904 of 1024.
    private static let cornerRatio: CGFloat = 0.2237
    private static let markInset: CGFloat = 120 / 1024
}

#Preview {
    HStack(spacing: 20) {
        AnalyzingMark()
            .frame(width: 52, height: 52)
        AnalyzingMark()
            .frame(width: 120, height: 120)
    }
    .padding(40)
}
