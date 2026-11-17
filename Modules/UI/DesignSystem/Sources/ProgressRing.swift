import SwiftUI

/// Кольцо общего прогресса сжатия с подписью в центре.
public struct ProgressRing<Label: View>: View {
    private let progress: Double
    private let label: Label
    @ScaledMetric(relativeTo: .largeTitle)
    private var diameter: CGFloat = 208
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    public init(progress: Double, @ViewBuilder label: () -> Label) {
        self.progress = min(1, max(0, progress))
        self.label = label()
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(Color(uiColor: .systemGray5), lineWidth: 14)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .smooth, value: progress)
            label
                .padding(24)
        }
        .frame(width: min(diameter, 320), height: min(diameter, 320))
    }
}

#Preview {
    ProgressRing(progress: 0.55) {
        Text("7 из 12").font(.largeTitle.bold())
    }
}
