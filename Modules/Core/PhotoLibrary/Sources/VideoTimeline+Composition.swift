import AVFoundation
import SpacelyCore

extension VideoTimeline {
    /// Описание композиции «Фото» (замедленное видео): все участки берутся из одного файла.
    ///
    /// `nil` — композиция собрана из нескольких файлов или в ней нет видео: такие очередь не сжимает.
    /// Микс звука (`AVAudioMix`) не переносится: громкость в замедленном участке останется исходной.
    static func described(_ composition: AVComposition) -> (sourceURL: URL, timeline: VideoTimeline)? {
        var sourceURL: URL?
        var tracks: [Track] = []
        var hasVideo = false
        for track in composition.tracks where track.mediaType == .video || track.mediaType == .audio {
            var sourceTrackID: CMPersistentTrackID?
            var segments: [Segment] = []
            for segment in track.segments {
                guard let target = TimeRange(segment.timeMapping.target) else { return nil }
                if segment.isEmpty {
                    segments.append(Segment(source: nil, target: target))
                    continue
                }
                guard let url = segment.sourceURL, let source = TimeRange(segment.timeMapping.source) else {
                    return nil
                }
                if let sourceURL, sourceURL != url { return nil }
                if let sourceTrackID, sourceTrackID != segment.sourceTrackID { return nil }
                sourceURL = url
                sourceTrackID = segment.sourceTrackID
                segments.append(Segment(source: source, target: target))
            }
            // Дорожка без единого участка из файла ничего не добавляет.
            guard let sourceTrackID else { continue }
            hasVideo = hasVideo || track.mediaType == .video
            tracks.append(Track(sourceTrackID: sourceTrackID, segments: segments))
        }
        guard let sourceURL, hasVideo else { return nil }
        return (sourceURL, VideoTimeline(tracks: tracks))
    }
}

extension VideoTimeline.Time {
    init?(_ time: CMTime) {
        guard time.isNumeric else { return nil }
        self.init(value: time.value, timescale: time.timescale)
    }
}

extension VideoTimeline.TimeRange {
    init?(_ range: CMTimeRange) {
        guard let start = VideoTimeline.Time(range.start), let duration = VideoTimeline.Time(range.duration) else {
            return nil
        }
        self.init(start: start, duration: duration)
    }
}
