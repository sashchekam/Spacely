import CoreGraphics
import Dependencies
import DependenciesMacros
import Foundation

/// Превью файлов галереи для сетки, прогресса и результата.
/// Живая реализация — `ThumbnailClient.live()` в модуле `PhotoLibrary` (`PHCachingImageManager`).
@DependencyClient
public struct ThumbnailClient: Sendable {
    /// Превью не меньше `pixelSize` (с сохранением пропорций, уже повёрнутое); `nil` — превью нет.
    /// Отмена задачи отменяет запрос.
    public var image: @Sendable (_ assetID: String, _ pixelSize: CGSize) async -> CGImage?
}

extension ThumbnailClient: TestDependencyKey {
    public static let testValue = ThumbnailClient()

    /// Однотонные «снимки» из палитры макетов; цвет зависит от `assetID`, поэтому одинаков при каждом запуске.
    public static let previewValue = ThumbnailClient(
        image: { assetID, _ in PreviewThumbnail.image(for: assetID) }
    )
}

extension DependencyValues {
    public var thumbnails: ThumbnailClient {
        get { self[ThumbnailClient.self] }
        set { self[ThumbnailClient.self] = newValue }
    }
}

private enum PreviewThumbnail {
    static let palette: [(UInt8, UInt8, UInt8)] = [
        (0x8F, 0xA9, 0xB8), (0xB5, 0x9C, 0x84), (0x7F, 0x9A, 0x86), (0xA8, 0x98, 0xB9), (0xC2, 0xA5, 0x74),
        (0x7F, 0x95, 0xA8), (0x9C, 0xAA, 0x8C), (0xB8, 0x8F, 0x8F), (0x8D, 0x9C, 0xBD), (0xA9, 0xA0, 0x8F),
    ]

    static func image(for assetID: String) -> CGImage? {
        // Стабильный хэш (`hashValue` меняется между запусками).
        let index = assetID.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % palette.count
        let (red, green, blue) = palette[index]
        let size = 64
        guard
            let context = CGContext(
                data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(
            CGColor(srgbRed: CGFloat(red) / 255, green: CGFloat(green) / 255, blue: CGFloat(blue) / 255, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        // Светлый «горизонт», чтобы превью не выглядело заливкой.
        context.setFillColor(CGColor(gray: 1, alpha: 0.18))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size / 3))
        return context.makeImage()
    }
}
