import Foundation

public struct LibraryScan: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        /// Full scan (first launch or an expired change token).
        case scanning(processed: Int, total: Int)
        /// Applying library changes since last time; `items` holds cached data.
        case updating
        case upToDate
    }

    public var phase: Phase
    /// Including incompressible (GIF) and excluded-by-default files. Unordered.
    public var items: [MediaItem]

    public init(phase: Phase, items: [MediaItem]) {
        self.phase = phase
        self.items = items
    }
}

extension LibraryScan.Phase {
    /// 0…1; `nil` when progress isn't measured.
    public var fractionCompleted: Double? {
        guard case .scanning(let processed, let total) = self else { return nil }
        return total > 0 ? min(1, Double(processed) / Double(total)) : 1
    }
}
