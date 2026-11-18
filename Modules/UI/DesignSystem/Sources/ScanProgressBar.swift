import SwiftUI
import UIKit

/// `fraction == nil` means the remaining work is unknown: a short segment slides along the bar (static with Reduce
/// Motion). VoiceOver reads the caption next to it; the bar itself is hidden.
public struct ScanProgressBar: View {
    private let fraction: Double?
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    public init(fraction: Double?) {
        self.fraction = fraction.map { min(max($0, 0), 1) }
    }

    public var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(uiColor: .systemGray5))
                if let fraction {
                    Capsule()
                        .fill(.tint)
                        .frame(width: max(height, width * fraction))
                        .shimmering()
                } else {
                    indeterminate(width: width)
                }
            }
        }
        .frame(height: 8)
        .clipShape(Capsule())
        .animation(.smooth(duration: 0.4), value: fraction)
        .accessibilityHidden(true)
    }

    private func indeterminate(width: CGFloat) -> some View {
        let segment = width * 0.3
        return TimelineView(.animation(paused: reduceMotion)) { context in
            Capsule()
                .fill(.tint)
                .frame(width: segment)
                .offset(x: reduceMotion ? 0 : -segment + (width + segment) * Self.position(at: context.date))
        }
    }

    private static let period: Double = 1.3

    /// 0…1, with ease in and out.
    static func position(at date: Date) -> CGFloat {
        let linear = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
        return linear * linear * (3 - 2 * linear)
    }
}

#Preview {
    VStack(spacing: 20) {
        ScanProgressBar(fraction: nil)
        ScanProgressBar(fraction: 0)
        ScanProgressBar(fraction: 0.35)
        ScanProgressBar(fraction: 1)
    }
    .padding(40)
    .tint(.teal)
}
