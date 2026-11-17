import Foundation

/// Как «Фото» собирают видео из файла оригинала, если показывают не сам файл, — например, замедленное видео:
/// оно хранится с высокой частотой кадров, а участок замедления задаётся композицией.
///
/// Загрузчик переводит композицию PhotoKit (`AVComposition`) в это описание, компрессор собирает её заново
/// из копии файла. Так в очереди остаются только файлы и значения: вход компрессора можно сохранить,
/// повторить и проверить тестом.
public struct VideoTimeline: Hashable, Sendable {
    /// Момент или длительность — рациональное число, как `CMTime`: `value / timescale` секунд.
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

    /// Участок дорожки результата.
    public struct Segment: Hashable, Sendable {
        /// Откуда берётся участок в файле; `nil` — пустой участок без кадров.
        public var source: TimeRange?
        /// Где он в результате. Длительность больше исходной — участок замедлен.
        public var target: TimeRange

        public init(source: TimeRange?, target: TimeRange) {
            self.source = source
            self.target = target
        }

        /// Участок растянут или сжат по времени.
        public var isRetimed: Bool {
            guard let source else { return false }
            return abs(source.duration.seconds - target.duration.seconds) > 1e-6
        }
    }

    /// Дорожка результата: дорожка файла (`sourceTrackID`), разложенная по участкам.
    public struct Track: Hashable, Sendable {
        /// `CMPersistentTrackID` дорожки в файле.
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

    /// Есть замедленные (или ускоренные) участки: звук нужно перекодировать, скопировать его нельзя.
    public var isRetimed: Bool {
        tracks.contains { $0.segments.contains(where: \.isRetimed) }
    }
}
