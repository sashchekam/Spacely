import SwiftUI

public struct AnalyzingMark: View {
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    public init() { }

    public var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                RoundedRectangle(cornerRadius: side * Self.cornerRatio, style: .continuous)
                    .fill(SpacelyMark.background)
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
    static let depth: CGFloat = 0.6

    /// Smoothly 0 → `depth` → 0 over a period.
    static func compression(at date: Date) -> CGFloat {
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
        return depth * (1 - cos(2 * .pi * phase)) / 2
    }

    /// Match the icon's proportions (`scripts/app-icon.sh`).
    private static let cornerRatio: CGFloat = 0.2237
    private static let markInset: CGFloat = 207 / 1254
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
