import Foundation

/// Filled by the scanner from `mediaSubtypes`, `sourceType` and the local history.
///
/// `rawValue` is stored in SwiftData; don't change existing bits.
public struct MediaTraits: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let screenshot = MediaTraits(rawValue: 1 << 0)
    public static let livePhoto = MediaTraits(rawValue: 1 << 1)
    /// HLG / Dolby Vision.
    public static let hdr = MediaTraits(rawValue: 1 << 2)
    /// The effect gets baked in on export.
    public static let slowMotion = MediaTraits(rawValue: 1 << 3)
    /// The adjustable depth of field is lost.
    public static let cinematic = MediaTraits(rawValue: 1 << 4)
    /// Stereo is lost.
    public static let spatial = MediaTraits(rawValue: 1 << 5)
    /// Can't be transferred to a new asset.
    public static let sharedAlbum = MediaTraits(rawValue: 1 << 6)
    /// Edits get baked in on compression.
    public static let edited = MediaTraits(rawValue: 1 << 7)
    /// Present in the local compression history.
    public static let compressedBySpacely = MediaTraits(rawValue: 1 << 8)
}
