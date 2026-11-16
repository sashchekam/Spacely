import Foundation
import UniformTypeIdentifiers

/// Формат исходного фото: от него зависят категория, правила сжатия и предупреждения.
///
/// `rawValue` хранится в SwiftData — не меняй его у существующих значений.
public enum PhotoFormat: String, CaseIterable, Codable, Hashable, Sendable {
    case heic
    case jpeg
    case png
    /// DNG, Apple ProRAW и RAW-форматы камер.
    case raw
    /// GIF и анимации — в MVP не сжимаются.
    case gif
    /// TIFF, WebP, BMP и прочие растровые форматы.
    case other

    /// Формат по UTI ресурса (`PHAssetResource.uniformTypeIdentifier`).
    public init(uniformTypeIdentifier identifier: String) {
        guard let type = UTType(identifier) else {
            self = .other
            return
        }
        // DNG и Apple ProRAW — `com.adobe.raw-image`.
        let matches: [(UTType, PhotoFormat)] = [
            (.rawImage, .raw), (UTType("com.adobe.raw-image") ?? .rawImage, .raw),
            (.heic, .heic), (.heif, .heic),
            (.jpeg, .jpeg), (.png, .png), (.gif, .gif),
        ]
        self = matches.first { type.conforms(to: $0.0) }?.1 ?? .other
    }

    /// Можно ли сжать файл этого формата в HEIC.
    public var isCompressible: Bool { self != .gif }
}
