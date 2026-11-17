import SwiftUI
import UIKit

/// Полоса прогресса долгой работы — капсула в стиле индикатора хранилища, по заполненной части бежит блик.
///
/// `fraction == nil` — сколько осталось, ещё неизвестно: по полосе ездит короткий отрезок (с «Уменьшением
/// движения» — стоит на месте). Прогресс для VoiceOver озвучивает подпись рядом, сама полоса скрыта.
public struct ScanProgressBar: View {
    private let fraction: Double?
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    /// - Parameter fraction: 0…1; `nil` — прогресс неизвестен.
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

    /// Отрезок проезжает полосу за 1,3 с.
    private static let period: Double = 1.3

    /// Положение отрезка 0…1, с разгоном и торможением.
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
