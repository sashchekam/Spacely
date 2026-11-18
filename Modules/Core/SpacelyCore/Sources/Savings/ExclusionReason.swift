import Foundation

/// Why a file isn't selected by default. Each reason can be turned off in settings.
///
/// `rawValue` is stored in user settings; don't change existing values.
public enum ExclusionReason: String, CaseIterable, Codable, Hashable, Sendable {
    /// Expected savings below 20%.
    case lowSavings = "low-savings"
    /// The effect gets baked in and editability is lost.
    case slowMotion = "slow-motion"
    /// The adjustable depth of field is lost.
    case cinematic
    /// Stereo is lost.
    case spatial
    /// Can't be transferred to a new asset.
    case sharedAlbum = "shared-album"
    case alreadyCompressed = "already-compressed"

    public var title: LocalizedStringResource {
        switch self {
        case .lowSavings: LocalizedStringResource("Не стоит сжимать", bundle: .module)
        case .slowMotion: LocalizedStringResource("Замедленное видео", bundle: .module)
        case .cinematic: LocalizedStringResource("Киноэффект", bundle: .module)
        case .spatial: LocalizedStringResource("Пространственное видео", bundle: .module)
        case .sharedAlbum: LocalizedStringResource("Из общего альбома", bundle: .module)
        case .alreadyCompressed: LocalizedStringResource("Уже сжато", bundle: .module)
        }
    }

    /// Regardless of settings (for badges and filters).
    public static func reasons(for item: MediaItem, estimate: SavingsEstimate) -> Set<ExclusionReason> {
        var reasons: Set<ExclusionReason> = []
        if !estimate.isWorthCompressing { reasons.insert(.lowSavings) }
        let traitReasons: [(MediaTraits, ExclusionReason)] = [
            (.slowMotion, .slowMotion),
            (.cinematic, .cinematic),
            (.spatial, .spatial),
            (.sharedAlbum, .sharedAlbum),
            (.compressedBySpacely, .alreadyCompressed),
        ]
        for (trait, reason) in traitReasons where item.traits.contains(trait) {
            reasons.insert(reason)
        }
        return reasons
    }
}

/// All are active by default.
public struct ExclusionSettings: Codable, Hashable, Sendable {
    public var activeReasons: Set<ExclusionReason>

    public init(activeReasons: Set<ExclusionReason> = Set(ExclusionReason.allCases)) {
        self.activeReasons = activeReasons
    }

    public static let `default` = ExclusionSettings()

    public func isActive(_ reason: ExclusionReason) -> Bool {
        activeReasons.contains(reason)
    }

    public mutating func set(_ reason: ExclusionReason, active: Bool) {
        if active {
            activeReasons.insert(reason)
        } else {
            activeReasons.remove(reason)
        }
    }

    // Settings store the disabled reasons: a reason added in a later version is on by default, and an unknown (removed)
    // one is skipped on decoding.
    private enum CodingKeys: String, CodingKey {
        case disabledReasons = "disabled"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let disabled = try container.decodeIfPresent([String].self, forKey: .disabledReasons) ?? []
        self.init(activeReasons: Set(ExclusionReason.allCases).subtracting(disabled.compactMap(ExclusionReason.init)))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let disabled = ExclusionReason.allCases.filter { !activeReasons.contains($0) }.map(\.rawValue)
        try container.encode(disabled, forKey: .disabledReasons)
    }

    public func isSelectedByDefault(_ item: MediaItem, estimate: SavingsEstimate) -> Bool {
        ExclusionReason.reasons(for: item, estimate: estimate).isDisjoint(with: activeReasons)
    }
}
