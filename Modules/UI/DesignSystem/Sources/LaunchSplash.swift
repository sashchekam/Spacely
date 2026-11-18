import SwiftUI
import UIKit

/// Элемент первого экрана, в который при запуске уходит фон сплэша.
public enum LaunchRevealTarget: Hashable, Sendable {
    /// Карточка «Можно освободить» на обзоре.
    case overviewSummary
    /// Круг с иллюстрацией первой страницы онбординга.
    case onboardingIllustration
}

/// Что делает сплэш.
public enum LaunchSplashPhase: Equatable, Sendable {
    /// Закрывает интерфейс, повторяя системный экран запуска: первый экран ещё не выбран.
    case covering
    /// Первый экран выбран: фон уходит в его элемент; `nil` — элемента нет, сплэш просто растворяется.
    case revealing(LaunchRevealTarget?)

    var target: LaunchRevealTarget? {
        if case .revealing(let target) = self { target } else { nil }
    }
}

/// Сплэш поверх интерфейса и переход от него к первому экрану.
///
/// Системный экран запуска (`UILaunchScreen`: цвет `LaunchBackground` и знак `LaunchMark` из каталога приложения)
/// сменяется этим сплэшем незаметно — он рисует то же самое. Когда первый экран выбран, весь переход ≈ 0,9 с:
/// 1. 0–300 мс — силуэт исходного размера сжимается до фото и гаснет, стрелки сходятся к центру;
/// 2. 200–650 мс — фон сжимается в элемент первого экрана (`launchRevealTarget`), знак уходит к нему и гаснет;
/// 3. 550–900 мс — фон растворяется, а содержимое экрана (`launchRevealContent(step:)`) поднимается на 12 pt
///    и проявляется с шагом 60 мс.
///
/// С «Уменьшением движения» или без элемента на экране сплэш просто растворяется за 250 мс.
public struct LaunchSplash<Content: View>: View {
    private let phase: LaunchSplashPhase?
    private let onFinished: () -> Void
    private let content: Content

    @State
    private var step: Step = .covering
    /// Сплэш растворяется на месте, не уходя в элемент экрана.
    @State
    private var dissolvesInPlace = false
    @State
    private var isContentRevealed: Bool
    @State
    private var targets = LaunchRevealTargets()
    /// Рамка сплэша (весь экран) в координатах окна — в них приходят рамки элементов-целей.
    @State
    private var screen: CGRect?
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    /// - Parameters:
    ///   - phase: `nil` — сплэша нет, содержимое видно сразу.
    ///   - onFinished: сплэш ушёл — убрать его из состояния.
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
                    .background {
                        WindowFrameProbe { probe in
                            screen = probe.frameInWindow
                        }
                        .ignoresSafeArea()
                    }
                    // Как только фон пошёл в элемент экрана, касания проходят к интерфейсу.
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
                    // Страховка: первый экран так и не выбран — не держим пользователя на сплэше.
                    guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
                    await reveal(nil)
                case .revealing(let target):
                    await reveal(target)
                }
            }
    }

    // MARK: - Отрисовка

    private func splash(size: CGSize) -> some View {
        let bounds = CGRect(origin: .zero, size: size)
        let shrunk = step >= .shrunk && !dissolvesInPlace ? visibleFrame(of: phase?.target) : nil
        let background = shrunk?.rect ?? bounds
        let isDissolved = step >= .dissolved
        return ZStack {
            RoundedRectangle(cornerRadius: shrunk?.cornerRadius ?? 0, style: .continuous)
                .fill(Color.launchBackground)
                .frame(width: background.width, height: background.height)
                .position(x: background.midX, y: background.midY)
                .opacity(isDissolved ? 0 : 1)
            SpacelyMark(compression: step >= .compressed ? 1 : 0)
                .frame(width: Self.markSide, height: Self.markSide)
                .scaleEffect(shrunk == nil ? 1 : 0.55)
                .opacity(shrunk == nil && !isDissolved ? 1 : 0)
                .position(x: background.midX, y: background.midY)
        }
    }

    /// Рамка элемента первого экрана в координатах сплэша; `nil` — элемента нет или он за пределами экрана
    /// (на iPad в портрете боковая панель с карточкой «Можно освободить» спрятана).
    private func visibleFrame(of target: LaunchRevealTarget?) -> LaunchRevealTargets.Frame? {
        guard let target, let screen, var frame = targets.frames[target] else { return nil }
        frame.rect = frame.rect.offsetBy(dx: -screen.minX, dy: -screen.minY)
        guard frame.rect.intersects(CGRect(origin: .zero, size: screen.size)) else { return nil }
        return frame
    }

    // MARK: - Переход

    private func reveal(_ target: LaunchRevealTarget?) async {
        guard step == .covering else { return }
        targets.refresh()
        // Экран мог появиться тем же обновлением, что запустило переход (онбординг), — ждём раскладки цели.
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
        withAnimation(.easeOut(duration: 0.3)) {
            step = .compressed
        }
        guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        targets.refresh()
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
            step = .shrunk
        }
        guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
        await dissolve(duration: 0.35)
    }

    /// Фон растворяется, содержимое проявляется; сплэш уходит из состояния, когда анимация отыграла.
    ///
    /// Конец отсчитывается по времени, а не `completion` у `withAnimation`: та ждёт все анимации транзакции, а
    /// проявление содержимого анимирует и экраны вне окна (ссылка при запуске открыла список — обзор лежит под ним
    /// в `NavigationStack`), их анимация не идёт, и `completion` не вызывается.
    private func dissolve(duration: Double) async {
        withAnimation(.easeOut(duration: duration)) {
            isContentRevealed = true
            step = .dissolved
        }
        // И при отмене `.task` (фаза сменилась, пока сплэш растворялся по страховочному таймеру): новый переход
        // не начнётся — сплэш уже не `.covering`, — и уйти из состояния он должен здесь.
        try? await Task.sleep(for: .seconds(duration))
        onFinished()
    }

    private enum Step: Int, Comparable {
        /// Как системный экран запуска.
        case covering
        /// Знак «сжат»: силуэт и стрелки погасли.
        case compressed
        /// Фон сжат в элемент первого экрана, знак ушёл к нему.
        case shrunk
        /// Фон растворился, содержимое экрана на месте.
        case dissolved

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Размер знака — как у `LaunchMark` на экране запуска.
    private static var markSide: CGFloat { 132 }
}

// MARK: - Первый экран

extension View {
    /// Элемент, в который при запуске сжимается фон сплэша: карточка «Можно освободить», иллюстрация онбординга.
    /// Подложка самого элемента должна быть видна — фон сплэша растворяется в неё.
    public func launchRevealTarget(_ target: LaunchRevealTarget, cornerRadius: CGFloat) -> some View {
        modifier(LaunchRevealTargetModifier(target: target, cornerRadius: cornerRadius))
    }

    /// Содержимое первого экрана: скрыто под сплэшем, затем поднимается на 12 pt и проявляется.
    /// `step` — очередь появления, шаг 60 мс.
    public func launchRevealContent(step: Int) -> some View {
        modifier(LaunchRevealContentModifier(step: step))
    }
}

/// Рамки элементов, в которые может уйти сплэш, — в координатах окна.
///
/// Экраны внутри `NavigationStack` живут в своих контроллерах, и preference оттуда до сплэша не доходят, поэтому
/// рамки передаются через объект. Меряет их UIKit (`WindowFrameProbe`), а не `.global` SwiftUI: на iOS 17 внутри
/// `TabView(.page)` `.global` отсчитывается от контроллера страницы, и цель оказывается на ≈ 50 pt выше.
@Observable
final class LaunchRevealTargets {
    struct Frame: Equatable {
        var rect: CGRect
        var cornerRadius: CGFloat
    }

    private(set) var frames: [LaunchRevealTarget: Frame] = [:]
    @ObservationIgnored
    private var probes: [LaunchRevealTarget: (probe: Weak<WindowFrameProbe.ProbeView>, cornerRadius: CGFloat)] = [:]

    /// Щуп цели изменил размер или попал в окно.
    func update(_ target: LaunchRevealTarget, probe: WindowFrameProbe.ProbeView, cornerRadius: CGFloat) {
        probes[target] = (Weak(probe), cornerRadius)
        guard let rect = probe.frameInWindow else { return }
        let frame = Frame(rect: rect, cornerRadius: cornerRadius)
        guard frames[target] != frame else { return }
        // Карточка может вырасти, пока фон летит к ней (например, загрузился объём хранилища).
        withAnimation(.smooth(duration: 0.3)) {
            frames[target] = frame
        }
    }

    /// Перечитать рамки: контейнер UIKit (страница, ячейка) мог сдвинуться, а щуп узнаёт только о своём размере.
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

/// Невидимый UIView: сообщает свою рамку в координатах окна, когда меняет размер или попадает в окно.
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

        /// Не во время прохода раскладки: изменение состояния SwiftUI посреди обновления не применится.
        private func report() {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                onLayout?(self)
            }
        }
    }
}

extension EnvironmentValues {
    /// Куда сообщать рамку элемента-цели; `nil` — сплэша нет.
    @Entry
    var launchRevealTargets: LaunchRevealTargets? = nil
    /// Содержимое первого экрана видно: сплэша нет или он уже растворяется.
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

extension Color {
    /// Фон экрана запуска и сплэша (`LaunchBackground` в каталоге приложения, с вариантом для тёмной темы).
    static var launchBackground: Color { Color("LaunchBackground", bundle: .main) }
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
