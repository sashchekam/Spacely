import Foundation

/// Such files are skipped when enqueuing.
public enum QueueRestriction: Hashable, Sendable, CaseIterable {
    /// GIFs and animations.
    case unsupportedFormat

    public var title: LocalizedStringResource {
        switch self {
        case .unsupportedFormat: LocalizedStringResource("Не сжимается", bundle: .module)
        }
    }

    public var explanation: LocalizedStringResource {
        switch self {
        case .unsupportedFormat:
            LocalizedStringResource("GIF и анимации не сжимаются.", bundle: .module)
        }
    }
}

extension MediaItem {
    /// `nil` if the queue will compress the file with these settings.
    ///
    /// A Live Photo is compressed as a still + video pair or, with "Keep Live Photos" off, into a still photo; slow
    /// motion keeps the effect as Photos shows it.
    public func queueRestriction(settings: CompressionSettings) -> QueueRestriction? {
        if category == nil { return .unsupportedFormat }
        return nil
    }
}
