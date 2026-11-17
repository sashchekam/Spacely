import CoreGraphics
import Dependencies
import DependenciesMacros
import Foundation

/// Кадры для сравнения до/после: оригинал и то, что из него сделает сжатие с этими настройками.
///
/// Живая реализация — `ComparisonClient.live(renderer:)` в модуле `CompressionQueue`: фото сжимается целиком,
/// у видео — короткий фрагмент вокруг выбранного момента (`ComparisonFrames.fragmentDuration`), чтобы кадр
/// появился быстро и с настоящими артефактами межкадрового сжатия.
@DependencyClient
public struct ComparisonClient: Sendable {
    /// - Parameter time: момент видео, с; у фото не используется.
    public var frames:
        @Sendable (_ item: MediaItem, _ settings: CompressionSettings, _ time: TimeInterval) async throws ->
            ComparisonFrames
}

/// Кадр оригинала и кадр результата — уже повёрнутые, не больше `maxPixelSize` по длинной стороне.
public struct ComparisonFrames: Equatable, Sendable {
    /// Длительность фрагмента видео, который сжимается для сравнения, с (спецификация: 3–5 с).
    public static let fragmentDuration: TimeInterval = 3
    /// Длинная сторона кадров: 48 Мп в памяти дважды не поместятся, а «Сбалансированно» и так уменьшает до 4032.
    public static let maxPixelSize = 4032

    public let id: UUID
    public var original: CGImage
    public var compressed: CGImage
    /// Момент видео, который показан; у фото — 0.
    public var time: TimeInterval

    public init(id: UUID = UUID(), original: CGImage, compressed: CGImage, time: TimeInterval = 0) {
        self.id = id
        self.original = original
        self.compressed = compressed
        self.time = time
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    /// Начало фрагмента видео длительностью `duration` вокруг момента `time`: момент — посередине, если хватает места.
    public static func fragmentStart(around time: TimeInterval, duration: TimeInterval) -> TimeInterval {
        let start = time - fragmentDuration / 2
        return max(0, min(start, duration - fragmentDuration))
    }
}

extension ComparisonClient: TestDependencyKey {
    public static let testValue = ComparisonClient()

    /// «Пейзаж» из палитры макетов; результат — тот же кадр, огрублённый уменьшением, чтобы разница была видна.
    public static let previewValue = ComparisonClient(
        frames: { item, settings, time in
            try await Task.sleep(for: .milliseconds(300))
            guard let original = PreviewLandscape.image(seed: item.id, coarseness: 1),
                let compressed = PreviewLandscape.image(
                    seed: item.id, coarseness: settings.preset == .maximum ? 12 : 6)
            else { throw CancellationError() }
            return ComparisonFrames(original: original, compressed: compressed, time: item.kind == .video ? time : 0)
        }
    )
}

extension DependencyValues {
    public var comparison: ComparisonClient {
        get { self[ComparisonClient.self] }
        set { self[ComparisonClient.self] = newValue }
    }
}

/// Кадр для моков: небо, солнце, горы, вода — как в макете сравнения.
enum PreviewLandscape {
    static func image(seed: String, coarseness: Int) -> CGImage? {
        let width = 1200
        let height = 1600
        guard let full = draw(width: width, height: height, seed: seed) else { return nil }
        guard coarseness > 1 else { return full }
        // Огрубление: уменьшить и растянуть обратно без сглаживания.
        let small = (width / coarseness, height / coarseness)
        guard let reduced = redraw(full, width: small.0, height: small.1, quality: .medium) else { return nil }
        return redraw(reduced, width: width, height: height, quality: .none)
    }

    private static func context(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func redraw(_ image: CGImage, width: Int, height: Int, quality: CGInterpolationQuality) -> CGImage? {
        guard let context = context(width: width, height: height) else { return nil }
        context.interpolationQuality = quality
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func draw(width: Int, height: Int, seed: String) -> CGImage? {
        guard let context = context(width: width, height: height) else { return nil }
        let shift = CGFloat(seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFF }) / 255
        let w = CGFloat(width)
        let h = CGFloat(height)
        func color(_ hex: UInt32) -> CGColor {
            CGColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        // Небо — градиент, на нём лучше всего видны полосы сжатия.
        if let gradient = CGGradient(
            colorsSpace: nil, colors: [color(0xA9C7DB), color(0xE4EEF2)] as CFArray, locations: [0, 1])
        {
            context.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: h * 0.4), options: [])
        }
        context.setFillColor(color(0xF2D7A0))
        context.fillEllipse(in: CGRect(x: w * (0.6 + 0.2 * shift), y: h * 0.72, width: w * 0.2, height: w * 0.2))
        func polygon(_ points: [(CGFloat, CGFloat)], _ fill: UInt32) {
            context.setFillColor(color(fill))
            context.beginPath()
            context.move(to: CGPoint(x: 0, y: 0))
            for (x, y) in points {
                context.addLine(to: CGPoint(x: x * w, y: y * h))
            }
            context.addLine(to: CGPoint(x: w, y: 0))
            context.closePath()
            context.fillPath()
        }
        polygon([(0, 0.4), (0.2, 0.57), (0.38, 0.46), (0.6, 0.64), (0.8, 0.5), (1, 0.59)], 0x7D9AAD)
        polygon([(0, 0.25), (0.26, 0.37), (0.5, 0.28), (0.77, 0.39), (1, 0.3)], 0x5E7D5A)
        context.setFillColor(color(0x8FB3C8))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h * 0.15))
        // Мелкая «рябь» на воде: детали, которые сжатие размывает.
        context.setStrokeColor(color(0xB9D2DF))
        context.setLineWidth(3)
        for row in 0..<12 {
            let y = h * 0.01 * CGFloat(row + 1)
            for column in 0..<8 {
                let x = w * (CGFloat(column) / 8 + 0.03 * CGFloat(row % 3))
                context.move(to: CGPoint(x: x, y: y))
                context.addLine(to: CGPoint(x: x + w * 0.05, y: y))
            }
        }
        context.strokePath()
        return context.makeImage()
    }
}
