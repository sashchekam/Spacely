import Foundation
import UniformTypeIdentifiers

/// `rawValue` is stored in SwiftData; don't change existing values.
public enum PhotoFormat: String, CaseIterable, Codable, Hashable, Sendable {
    case heic
    case jpeg
    case png
    /// DNG, Apple ProRAW and camera RAW formats.
    case raw
    /// Not compressed in the MVP.
    case gif
    /// TIFF, WebP, BMP and other raster formats.
    case other

    public init(uniformTypeIdentifier identifier: String) {
        guard let type = UTType(identifier) else {
            self = .other
            return
        }
        // DNG and Apple ProRAW are `com.adobe.raw-image`.
        let matches: [(UTType, PhotoFormat)] = [
            (.rawImage, .raw), (UTType("com.adobe.raw-image") ?? .rawImage, .raw),
            (.heic, .heic), (.heif, .heic),
            (.jpeg, .jpeg), (.png, .png), (.gif, .gif),
        ]
        self = matches.first { type.conforms(to: $0.0) }?.1 ?? .other
    }

    public var isCompressible: Bool { self != .gif }
}
