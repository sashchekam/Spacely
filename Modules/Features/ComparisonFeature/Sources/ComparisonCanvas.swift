import SwiftUI

/// Два кадра друг над другом: левее разделителя — оригинал, правее — результат сжатия.
///
/// - Перетаскивание двигает разделитель; при увеличении — сдвигает кадр, а разделитель тянется за ручку.
/// - Щипок и двойное касание увеличивают оба кадра одинаково — до 100% (пиксель кадра на пиксель экрана),
///   но не меньше чем вдвое.
/// - VoiceOver: разделитель — регулируемый элемент, увеличение — жестом зума.
struct ComparisonCanvas: View {
    let original: CGImage
    let compressed: CGImage
    @Binding
    var position: Double
    let originalLabel: String
    let compressedLabel: String

    @Environment(\.displayScale)
    private var displayScale
    @State
    private var scale: CGFloat = 1
    @State
    private var offset: CGSize = .zero
    @State
    private var baseScale: CGFloat = 1
    @State
    private var baseOffset: CGSize = .zero
    @State
    private var dragMode: DragMode?

    private enum DragMode {
        case divider, pan
    }

    /// Насколько близко к разделителю нужно коснуться, чтобы потянуть его при увеличении, pt.
    private static let handleReach: CGFloat = 32

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let fitted = fittedSize(in: size)
            let maxScale = maxScale(fitted: fitted)
            ZStack {
                layer(compressed, fitted: fitted)
                layer(original, fitted: fitted)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: size.width * position)
                    }
                // Разделитель — по видимой высоте кадра: поля над и под кадром остаются чистыми.
                let span = visibleSpan(size: size, fitted: fitted)
                divider(height: span.upperBound - span.lowerBound)
                    .position(x: size.width * position, y: (span.lowerBound + span.upperBound) / 2)
                labels(in: visibleRect(size: size, fitted: fitted))
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .contentShape(Rectangle())
            .gesture(drag(size: size, fitted: fitted))
            .simultaneousGesture(magnify(size: size, fitted: fitted, maxScale: maxScale))
            .simultaneousGesture(
                SpatialTapGesture(count: 2).onEnded { tap in
                    toggleZoom(at: tap.location, size: size, fitted: fitted, maxScale: maxScale)
                }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Сравнение до и после", bundle: .module))
            .accessibilityValue(
                Text("Оригинал слева, \(Int((position * 100).rounded())) %", bundle: .module)
            )
            .accessibilityHint(Text("Смахните вверх или вниз, чтобы сдвинуть разделитель", bundle: .module))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: position = min(1, position + 0.1)
                case .decrement: position = max(0, position - 0.1)
                @unknown default: break
                }
            }
            .accessibilityZoomAction { action in
                let target = action.direction == .zoomIn ? maxScale : 1
                setZoom(target, offset: .zero, size: size, fitted: fitted)
            }
            .accessibilityIdentifier("comparison.canvas")
        }
    }

    // MARK: - Слои

    private func layer(_ image: CGImage, fitted: CGSize) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: fitted.width, height: fitted.height)
            .scaleEffect(scale)
            .offset(offset)
    }

    private func divider(height: CGFloat) -> some View {
        ZStack {
            Rectangle()
                .fill(.white)
                .frame(width: 2, height: height)
                .shadow(color: .black.opacity(0.3), radius: 2)
            Circle()
                .fill(.white)
                .frame(width: 36, height: 36)
                .shadow(color: .black.opacity(0.3), radius: 3)
                .overlay {
                    Image(systemName: "chevron.left.chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.black)
                }
        }
        .allowsHitTesting(false)
    }

    /// Подписи — в верхних углах видимой части кадра, а не области: у горизонтального кадра над ним поле.
    private func labels(in rect: CGRect) -> some View {
        HStack(alignment: .top) {
            label(originalLabel)
            Spacer(minLength: 8)
            label(compressedLabel)
        }
        .padding(12)
        .frame(width: rect.width, height: rect.height, alignment: .top)
        .position(x: rect.midX, y: rect.midY)
        .allowsHitTesting(false)
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.black.opacity(0.6), in: Capsule())
            .lineLimit(2)
    }

    // MARK: - Геометрия

    /// Кадр, вписанный в область без увеличения.
    private func fittedSize(in size: CGSize) -> CGSize {
        let width = CGFloat(original.width)
        let height = CGFloat(original.height)
        guard width > 0, height > 0, size.width > 0, size.height > 0 else { return size }
        let ratio = min(size.width / width, size.height / height)
        return CGSize(width: width * ratio, height: height * ratio)
    }

    /// Где кадр по вертикали в области с учётом увеличения и сдвига.
    private func visibleSpan(size: CGSize, fitted: CGSize) -> ClosedRange<CGFloat> {
        let rect = visibleRect(size: size, fitted: fitted)
        return rect.minY...rect.maxY
    }

    /// Видимая часть кадра в координатах области.
    private func visibleRect(size: CGSize, fitted: CGSize) -> CGRect {
        let scaled = CGSize(width: fitted.width * scale, height: fitted.height * scale)
        let frame = CGRect(
            x: (size.width - scaled.width) / 2 + offset.width, y: (size.height - scaled.height) / 2 + offset.height,
            width: scaled.width, height: scaled.height)
        return frame.intersection(CGRect(origin: .zero, size: size))
    }

    /// 100%: пиксель кадра на пиксель экрана; не меньше 2×, чтобы и небольшой кадр можно было рассмотреть.
    private func maxScale(fitted: CGSize) -> CGFloat {
        guard fitted.width > 0 else { return 2 }
        return max(2, CGFloat(original.width) / (fitted.width * displayScale))
    }

    /// Сдвиг, при котором увеличенный кадр не уходит с экрана дальше своего края.
    private func clamped(_ offset: CGSize, scale: CGFloat, size: CGSize, fitted: CGSize) -> CGSize {
        let limitX = max(0, (fitted.width * scale - size.width) / 2)
        let limitY = max(0, (fitted.height * scale - size.height) / 2)
        return CGSize(
            width: min(max(offset.width, -limitX), limitX), height: min(max(offset.height, -limitY), limitY))
    }

    private func setZoom(_ newScale: CGFloat, offset newOffset: CGSize, size: CGSize, fitted: CGSize) {
        withAnimation(.snappy) {
            scale = newScale
            offset = clamped(newOffset, scale: newScale, size: size, fitted: fitted)
        }
        baseScale = scale
        baseOffset = offset
    }

    // MARK: - Жесты

    private func drag(size: CGSize, fitted: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if dragMode == nil {
                    let dividerX = size.width * position
                    let nearDivider = abs(value.startLocation.x - dividerX) < Self.handleReach
                    dragMode = scale <= 1.01 || nearDivider ? .divider : .pan
                }
                switch dragMode {
                case .divider:
                    position = min(max(value.location.x / max(size.width, 1), 0), 1)
                case .pan:
                    let moved = CGSize(
                        width: baseOffset.width + value.translation.width,
                        height: baseOffset.height + value.translation.height)
                    offset = clamped(moved, scale: scale, size: size, fitted: fitted)
                case nil:
                    break
                }
            }
            .onEnded { _ in
                dragMode = nil
                baseOffset = offset
            }
    }

    private func magnify(size: CGSize, fitted: CGSize, maxScale: CGFloat) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                scale = min(max(baseScale * value.magnification, 1), maxScale)
                offset = clamped(baseOffset, scale: scale, size: size, fitted: fitted)
            }
            .onEnded { _ in
                baseScale = scale
                baseOffset = offset
            }
    }

    /// Двойное касание: увеличить до 100% в точке касания или вернуть весь кадр.
    private func toggleZoom(at location: CGPoint, size: CGSize, fitted: CGSize, maxScale: CGFloat) {
        guard scale <= 1.01 else {
            setZoom(1, offset: .zero, size: size, fitted: fitted)
            return
        }
        // Точка касания остаётся на месте: смещение от центра растёт вместе с увеличением.
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let focus = CGSize(
            width: (center.x - location.x) * (maxScale - 1), height: (center.y - location.y) * (maxScale - 1))
        setZoom(maxScale, offset: focus, size: size, fitted: fitted)
    }
}
