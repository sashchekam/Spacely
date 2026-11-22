import SwiftUI
import UIKit

public enum LaunchRevealTarget: Hashable, Sendable {
    case overviewSummary
    case onboardingIllustration
}

public enum LaunchSplashPhase: Equatable, Sendable {
    /// Covers the UI, mirroring the system launch screen: the first screen isn't chosen yet.
    case covering
    /// `nil` when there's no element: the splash just dissolves.
    case revealing(LaunchRevealTarget?)

    var target: LaunchRevealTarget? {
        if case .revealing(let target) = self { target } else { nil }
    }
}

/// The splash over the UI and the transition from it to the first screen.
///
/// The system launch screen (`UILaunchScreen`: the app catalog's `LaunchBackground` color and `LaunchMark`)
/// is replaced by this splash invisibly, since it draws the same thing. Once the first screen is chosen, the
/// transition takes ≈ 0.9 s:
/// 1. 0–300 ms: the ribbon compresses along its vertical axis.
/// 2. 200–650 ms: the background shrinks into the first screen's element (`launchRevealTarget`), the mark
///    moves to it and fades.
/// 3. 550–900 ms: the background dissolves while the screen content (`launchRevealContent(step:)`) rises by
///    12 pt and fades in with a 60 ms step.
///
/// With Reduce Motion or without a target element the splash just dissolves in 250 ms.
public struct LaunchSplash<Content: View>: View {
    private let phase: LaunchSplashPhase?
    private let onFinished: () -> Void
    private let content: Content

    @State
    private var step: Step = .covering
    @State
    private var dissolvesInPlace = false
    @State
    private var isContentRevealed: Bool
    @State
    private var appearedAt: ContinuousClock.Instant?
    @State
    private var targets = LaunchRevealTargets()
    /// Window coordinates, matching the target frames.
    @State
    private var screen: CGRect?
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    /// - Parameters:
    ///   - phase: `nil` means no splash, the content is visible right away.
    ///   - onFinished: the splash is gone and should be removed from state.
    public init(
        phase: LaunchSplashPhase?, onFinished: @escaping () -> Void, @ViewBuilder content: () -> Content
    ) {
        self.phase = phase
        self.onFinished = onFinished
        self.content = content()
        _isContentRevealed = State(initialValue: phase == nil)
    }

    public var body: some View {
        content
            .environment(\.launchRevealTargets, phase == nil ? nil : targets)
            .environment(\.isLaunchContentRevealed, isContentRevealed)
            .overlay {
                if phase != nil {
                    GeometryReader { proxy in
                        splash(size: proxy.size)
                    }
                    .ignoresSafeArea()
                    .onAppear { appearedAt = ContinuousClock().now }
                    .background {
                        WindowFrameProbe { probe in
                            screen = probe.frameInWindow
                        }
                        .ignoresSafeArea()
                    }
                    // Touches pass through to the UI as soon as the background heads to the target.
                    .allowsHitTesting(step < .shrunk)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "Spacely"))
                    .accessibilityAddTraits(.isImage)
                    .accessibilityIdentifier("launch.splash")
                }
            }
            .task(id: phase) {
                switch phase {
                case nil:
                    return
                case .covering:
                    // Safety net: if the first screen is never chosen, don't keep the user on the splash.
                    guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                    await reveal(nil)
                case .revealing(let target):
                    await reveal(target)
                }
            }
    }

    // MARK: - Drawing

    private func splash(size: CGSize) -> some View {
        let bounds = CGRect(origin: .zero, size: size)
        let shrunk = step >= .shrunk && !dissolvesInPlace ? visibleFrame(of: phase?.target) : nil
        let background = shrunk?.rect ?? bounds
        let isDissolved = step >= .dissolved
        return ZStack {
            RoundedRectangle(cornerRadius: shrunk?.cornerRadius ?? 0, style: .continuous)
                .fill(SpacelyMark.background)
                .frame(width: background.width, height: background.height)
                .position(x: background.midX, y: background.midY)
                .opacity(isDissolved ? 0 : 1)
            SpacelyMark(compression: step >= .folded ? 1 : 0)
                .frame(width: Self.markSide, height: Self.markSide)
                .scaleEffect(shrunk == nil ? 1 : 0.62)
                .opacity(shrunk == nil && !isDissolved ? 1 : 0)
                .position(x: background.midX, y: background.midY)
        }
    }

    /// `nil` if there's no element or it's off screen (on iPad in portrait the sidebar with the total card is hidden).
    private func visibleFrame(of target: LaunchRevealTarget?) -> LaunchRevealTargets.Frame? {
        guard let target, let screen, var frame = targets.frames[target] else { return nil }
        frame.rect = frame.rect.offsetBy(dx: -screen.minX, dy: -screen.minY)
        guard frame.rect.intersects(CGRect(origin: .zero, size: screen.size)) else { return nil }
        return frame
    }

    // MARK: - Transition

    private func reveal(_ target: LaunchRevealTarget?) async {
        guard step == .covering else { return }
        targets.refresh()
        // The screen may have appeared in the same update that started the transition (onboarding): wait for the
        // target's layout.
        var attempts = 0
        while !reduceMotion, target != nil, visibleFrame(of: target) == nil, attempts < 15 {
            guard (try? await Task.sleep(for: .milliseconds(20))) != nil else { return }
            targets.refresh()
            attempts += 1
        }
        if reduceMotion || visibleFrame(of: target) == nil {
            dissolvesInPlace = true
            await dissolve(duration: 0.25)
            return
        }
        // The system is still fading out its static launch snapshot when the first SwiftUI frame appears.
        if let appearedAt {
            let handoff = appearedAt.advanced(by: .milliseconds(220))
            guard (try? await ContinuousClock().sleep(until: handoff)) != nil else { return }
        }
        withAnimation(.easeOut(duration: 0.3)) {
            step = .folded
        }
        guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        targets.refresh()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
            step = .shrunk
        }
        guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
        await dissolve(duration: 0.35)
    }

    /// The end is timed rather than using `withAnimation`'s `completion`: that waits for every animation in the
    /// transaction, and revealing the content also animates off-window screens (a launch link opened a list, the
    /// overview lies under it in `NavigationStack`); their animations never run, so `completion` is never called.
    private func dissolve(duration: Double) async {
        withAnimation(.easeOut(duration: duration)) {
            isContentRevealed = true
            step = .dissolved
        }
        // Also on `.task` cancellation (the phase changed while dissolving by the safety timer): no new transition will
        // start since the splash is no longer `.covering`, so it must leave the state here.
        try? await Task.sleep(for: .seconds(duration))
        onFinished()
    }

    private enum Step: Int, Comparable {
        case covering
        case folded
        /// The background has shrunk into the target, the mark has moved to it.
        case shrunk
        case dissolved

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Same as `LaunchMark` on the launch screen.
    private static var markSide: CGFloat { 132 }
}

// MARK: - First screen

extension View {
    /// The splash background shrinks into this element at launch (the total card, the onboarding illustration). The
    /// element's own background must be visible, since the splash dissolves into it.
    public func launchRevealTarget(_ target: LaunchRevealTarget, cornerRadius: CGFloat) -> some View {
        modifier(LaunchRevealTargetModifier(target: target, cornerRadius: cornerRadius))
    }

    /// Hidden under the splash, then rises by 12 pt and fades in. `step` is the order, 60 ms apart.
    public func launchRevealContent(step: Int) -> some View {
        modifier(LaunchRevealContentModifier(step: step))
    }
}

/// Frames of the splash targets in window coordinates.
///
/// Screens inside `NavigationStack` live in their own controllers and preferences from there don't reach the splash, so
/// frames are passed through an object. They're measured by UIKit (`WindowFrameProbe`) rather than SwiftUI's `.global`:
/// on iOS 17 inside `TabView(.page)` `.global` is relative to the page controller, putting the target ≈ 50 pt higher.
@Observable
final class LaunchRevealTargets {
    struct Frame: Equatable {
        var rect: CGRect
        var cornerRadius: CGFloat
    }

    private(set) var frames: [LaunchRevealTarget: Frame] = [:]
    @ObservationIgnored
    private var probes: [LaunchRevealTarget: (probe: Weak<WindowFrameProbe.ProbeView>, cornerRadius: CGFloat)] = [:]

    func update(_ target: LaunchRevealTarget, probe: WindowFrameProbe.ProbeView, cornerRadius: CGFloat) {
        probes[target] = (Weak(probe), cornerRadius)
        guard let rect = probe.frameInWindow else { return }
        let frame = Frame(rect: rect, cornerRadius: cornerRadius)
        guard frames[target] != frame else { return }
        // The card may grow while the background flies to it (e.g. the storage size loaded).
        withAnimation(.smooth(duration: 0.3)) {
            frames[target] = frame
        }
    }

    /// A UIKit container (page, cell) may have moved, while the probe only learns about its own size.
    func refresh() {
        for (target, entry) in probes {
            guard let rect = entry.probe.value?.frameInWindow else { continue }
            let frame = Frame(rect: rect, cornerRadius: entry.cornerRadius)
            if frames[target] != frame {
                frames[target] = frame
            }
        }
    }
}

struct Weak<Value: AnyObject> {
    weak var value: Value?

    init(_ value: Value) {
        self.value = value
    }
}

/// Reports its window frame when it resizes or enters a window.
struct WindowFrameProbe: UIViewRepresentable {
    let onLayout: (ProbeView) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.onLayout = onLayout
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.onLayout = onLayout
    }

    final class ProbeView: UIView {
        var onLayout: ((ProbeView) -> Void)?

        var frameInWindow: CGRect? {
            guard window != nil else { return nil }
            return convert(bounds, to: nil)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        /// Not during a layout pass: a SwiftUI state change in the middle of an update isn't applied.
        private func report() {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                onLayout?(self)
            }
        }
    }
}

extension EnvironmentValues {
    /// `nil` when there's no splash.
    @Entry
    var launchRevealTargets: LaunchRevealTargets? = nil
    /// No splash, or it's already dissolving.
    @Entry
    var isLaunchContentRevealed = true
}

private struct LaunchRevealTargetModifier: ViewModifier {
    let target: LaunchRevealTarget
    let cornerRadius: CGFloat
    @Environment(\.launchRevealTargets)
    private var targets

    func body(content: Content) -> some View {
        content.background {
            if let targets {
                WindowFrameProbe { probe in
                    targets.update(target, probe: probe, cornerRadius: cornerRadius)
                }
                .accessibilityHidden(true)
            }
        }
    }
}

private struct LaunchRevealContentModifier: ViewModifier {
    let step: Int
    @Environment(\.isLaunchContentRevealed)
    private var isRevealed
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(isRevealed ? 1 : 0)
            .offset(y: isRevealed || reduceMotion ? 0 : 12)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.35).delay(Double(step) * 0.06), value: isRevealed)
    }
}

#Preview("Сплэш → карточка") {
    @Previewable @State
    var phase: LaunchSplashPhase? = .covering
    LaunchSplash(phase: phase) {
        phase = nil
    } content: {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "≈ 8,4 ГБ")
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .launchRevealContent(step: 1)
                .frame(maxWidth: .infinity, minHeight: 140, alignment: .leading)
                .card(padding: 20, cornerRadius: 22)
                .launchRevealTarget(.overviewSummary, cornerRadius: 22)
            RoundedRectangle(cornerRadius: 18).fill(.cardBackground).frame(height: 240)
                .launchRevealContent(step: 2)
            Spacer()
        }
        .padding(16)
        .background(.screenBackground)
    }
    .task {
        try? await Task.sleep(for: .seconds(1))
        phase = .revealing(.overviewSummary)
    }
}
