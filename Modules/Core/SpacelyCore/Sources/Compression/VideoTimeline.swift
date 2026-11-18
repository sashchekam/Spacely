import Foundation

/// How Photos assembles a video from the original file when it doesn't show the file itself, e.g. slow motion: it's
/// stored at a high frame rate and the slowed range is defined by a composition.
///
/// The loader converts the PhotoKit composition (`AVComposition`) into this description and the compressor rebuilds it
/// from the file copy. This keeps the queue to plain files and values: the compressor input can be persisted, retried
/// and tested.
public struct VideoTimeline: Hashable, Sendable {
    /// A rational number like `CMTime`: `value / timescale` seconds.
    public struct Time: Hashable, Sendable {
        public var value: Int64
        public var timescale: Int32

        public init(value: Int64, timescale: Int32) {
            self.value = value
            self.timescale = timescale
        }

        public var seconds: Double { timescale > 0 ? Double(value) / Double(timescale) : 0 }
    }

    public struct TimeRange: Hashable, Sendable {
        public var start: Time
        public var duration: Time

        public init(start: Time, duration: Time) {
            self.start = start
            self.duration = duration
        }
    }

    public struct Segment: Hashable, Sendable {
        /// `nil` is an empty range without frames.
        public var source: TimeRange?
        /// A longer duration than the source means the range is slowed down.
        public var target: TimeRange

        public init(source: TimeRange?, target: TimeRange) {
            self.source = source
            self.target = target
        }

        public var isRetimed: Bool {
            guard let source else { return false }
            return abs(source.duration.seconds - target.duration.seconds) > 1e-6
        }
    }

    public struct Track: Hashable, Sendable {
        public var sourceTrackID: Int32
        public var segments: [Segment]

        public init(sourceTrackID: Int32, segments: [Segment]) {
            self.sourceTrackID = sourceTrackID
            self.segments = segments
        }
    }

    public var tracks: [Track]

    public init(tracks: [Track]) {
        self.tracks = tracks
    }

    /// Audio has to be re-encoded, it can't be passed through.
    public var isRetimed: Bool {
        tracks.contains { $0.segments.contains(where: \.isRetimed) }
    }
}
