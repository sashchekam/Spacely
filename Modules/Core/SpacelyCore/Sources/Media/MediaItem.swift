import Foundation

/// A library file as the domain sees it: metadata only, no PhotoKit, so all calculations are testable without library
/// access.
public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var kind: MediaKind
    /// `nil` for videos.
    public var photoFormat: PhotoFormat?
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Seconds; 0 for photos.
    public var duration: TimeInterval
    /// Bytes: the primary resource (photo or video) plus the Live Photo paired video.
    ///
    /// Edits in Photos aren't counted: rendered versions belong to Photos and disappear with the original on replace,
    /// but there's no public API for their size.
    public var fileSize: Int64
    /// Bytes, included in `fileSize`; 0 for other files.
    public var pairedVideoSize: Int64
    /// The size wasn't read but estimated from duration, resolution and type (the `FileSizeProvider` fallback).
    public var isFileSizeEstimated: Bool
    public var creationDate: Date?
    public var traits: MediaTraits

    public init(
        id: String,
        kind: MediaKind,
        photoFormat: PhotoFormat? = nil,
        pixelWidth: Int,
        pixelHeight: Int,
        duration: TimeInterval = 0,
        fileSize: Int64,
        pairedVideoSize: Int64 = 0,
        isFileSizeEstimated: Bool = false,
        creationDate: Date? = nil,
        traits: MediaTraits = []
    ) {
        self.id = id
        self.kind = kind
        self.photoFormat = photoFormat
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.fileSize = fileSize
        self.pairedVideoSize = min(max(0, pairedVideoSize), fileSize)
        self.isFileSizeEstimated = isFileSizeEstimated
        self.creationDate = creationDate
        self.traits = traits
    }
}

extension MediaItem {
    public var primaryFileSize: Int64 { fileSize - pairedVideoSize }

    public var hasPairedVideo: Bool { pairedVideoSize > 0 }

    /// `nil` if the file isn't compressible (GIF). Doesn't include the "Large videos" subcategory, see `categories`.
    public var category: MediaCategory? {
        switch kind {
        case .video:
            return .videos
        case .photo:
            let format = photoFormat ?? .other
            guard format.isCompressible else { return nil }
            if format == .raw { return .raw }
            if traits.contains(.screenshot) { return .screenshots }
            return .photos
        }
    }

    public var categories: Set<MediaCategory> {
        guard let category else { return [] }
        var result: Set<MediaCategory> = [category]
        if kind == .video, fileSize > CompressionRules.largeVideoThreshold {
            result.insert(.largeVideos)
        }
        return result
    }

    public func belongs(to category: MediaCategory) -> Bool {
        categories.contains(category)
    }
}
