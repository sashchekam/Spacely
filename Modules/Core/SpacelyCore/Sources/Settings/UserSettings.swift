import Foundation
import Sharing

/// Defaults for a new batch and file selection rules, shared by all screens via `@Shared(.userSettings)`.
///
/// Stored as JSON; missing fields decode to defaults, so new settings don't break a saved file. Don't rename keys or
/// change `rawValue`s of nested enums.
public struct UserSettings: Codable, Hashable, Sendable {
    public var preset: CompressionPreset
    /// Can be changed for each batch.
    public var saveMode: SaveMode
    public var videoCodec: VideoCodec
    public var removesLocation: Bool
    /// Off: Live Photos are compressed into still photos.
    public var keepsLivePhotos: Bool
    public var exclusions: ExclusionSettings
    /// Chosen right in the list.
    public var browserColumns: GridColumns
    /// Anonymous usage statistics (Firebase Analytics); on by default, off in settings.
    public var sharesAnalytics: Bool

    public init(
        preset: CompressionPreset = .default,
        saveMode: SaveMode = .default,
        videoCodec: VideoCodec = .hevc,
        removesLocation: Bool = false,
        keepsLivePhotos: Bool = true,
        exclusions: ExclusionSettings = .default,
        browserColumns: GridColumns = .default,
        sharesAnalytics: Bool = true
    ) {
        self.preset = preset
        self.saveMode = saveMode
        self.videoCodec = videoCodec
        self.removesLocation = removesLocation
        self.keepsLivePhotos = keepsLivePhotos
        self.exclusions = exclusions
        self.browserColumns = browserColumns
        self.sharesAnalytics = sharesAnalytics
    }

    public var compressionSettings: CompressionSettings {
        var settings = CompressionSettings(preset: preset)
        settings.video.codec = videoCodec
        settings.removesLocation = removesLocation
        settings.keepsLivePhotos = keepsLivePhotos
        return settings
    }

    /// For the overview total and badges.
    public var estimator: SavingsEstimator {
        SavingsEstimator(settings: compressionSettings)
    }

    /// Only what changes estimates and the default selection: no grid columns, no analytics consent. Subscribers that
    /// recompute estimates compare these, so changing columns recomputes nothing.
    public var forEstimates: UserSettings {
        var settings = self
        settings.browserColumns = .default
        settings.sharesAnalytics = true
        return settings
    }

    private enum CodingKeys: String, CodingKey {
        case preset, saveMode, videoCodec, removesLocation, keepsLivePhotos, exclusions, browserColumns, sharesAnalytics
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = UserSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            // An unknown value (e.g. a removed preset) decodes as missing.
            ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        self.init(
            preset: value(.preset, defaults.preset),
            saveMode: value(.saveMode, defaults.saveMode),
            videoCodec: value(.videoCodec, defaults.videoCodec),
            removesLocation: value(.removesLocation, defaults.removesLocation),
            keepsLivePhotos: value(.keepsLivePhotos, defaults.keepsLivePhotos),
            exclusions: value(.exclusions, defaults.exclusions),
            browserColumns: value(.browserColumns, defaults.browserColumns),
            sharesAnalytics: value(.sharesAnalytics, defaults.sharesAnalytics)
        )
    }
}

/// Exactly this many columns in compact width (iPhone, iPad's middle column); in regular width the grid is adaptive and
/// the value sets the thumbnail size.
///
/// `rawValue` is stored in user settings; don't change existing values.
public enum GridColumns: Int, CaseIterable, Codable, Hashable, Sendable {
    case three = 3
    case four = 4
    case five = 5

    public static let `default`: GridColumns = .three
}

extension SharedReaderKey where Self == FileStorageKey<UserSettings>.Default {
    /// Stored in `Application Support/UserSettings.json`. In tests and previews (`-SpacelyMock YES`) it's in memory:
    /// `FileStorage` is replaced via the `defaultFileStorage` dependency.
    public static var userSettings: Self {
        Self[
            .fileStorage(.applicationSupportDirectory.appending(component: "UserSettings.json")),
            default: UserSettings()
        ]
    }
}

extension LibrarySummary {
    public init(items: some Sequence<MediaItem>, settings: UserSettings) {
        self.init(items: items, estimator: settings.estimator, exclusions: settings.exclusions)
    }
}

extension Sequence where Element == MediaItem {
    public func defaultSelection(in category: MediaCategory, settings: UserSettings) -> [MediaItem] {
        defaultSelection(in: category, settings: settings.compressionSettings, exclusions: settings.exclusions)
    }
}
