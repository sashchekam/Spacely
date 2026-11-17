import SwiftUI

/// Знак Spacely в плитке цвета экрана запуска (как иконка приложения), который «сжимает» фото: силуэт исходного
/// размера и стрелки сходятся к фото и расходятся обратно. Индикатор долгой работы с галереей — анализа при первом
/// запуске. С «Уменьшением движения» знак неподвижен.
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

    /// Длительность «сжатия» и возврата, с.
    static let period: Double = 2.4
    /// Насколько сжимается знак: при 1 силуэт и стрелки гаснут совсем, а им нужно оставаться видимыми.
    static let depth: CGFloat = 0.6

    /// Плавно 0 → `depth` → 0 за период.
    static func compression(at date: Date) -> CGFloat {
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
        return depth * (1 - cos(2 * .pi * phase)) / 2
    }

    /// Скругление и поле вокруг знака — как у иконки (`scripts/app-icon.sh`): видимая область знака 120…904 из 1024.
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
