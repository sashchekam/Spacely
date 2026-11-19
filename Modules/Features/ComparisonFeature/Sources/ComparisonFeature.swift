import ComposableArchitecture
import Foundation
import SpacelyCore

/// The result is what the queue would make with the user's default settings; for a video, a frame from a short clip
/// around the chosen moment (`ComparisonClient`).
@Reducer
public struct ComparisonFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        public var itemID: String
        /// `nil` until the scanner provides the file.
        public var item: MediaItem?
        public var frames: ComparisonFrames?
        public var isLoading = false
        /// Deleted or outside limited access.
        public var isMissing = false
        public var errorMessage: String?
        /// 0…1; the original is to the left.
        public var position = 0.5
        /// Seconds. The frame is recomputed when the user releases the scrubber.
        public var time: TimeInterval = 0
        @Shared(.userSettings)
        public var settings

        public init(itemID: String, item: MediaItem? = nil) {
            self.itemID = itemID
            self.item = item
            if let item, item.kind == .video {
                time = item.duration / 2
            }
        }

        public var compressionSettings: CompressionSettings { settings.compressionSettings }

        /// For the whole file with default settings.
        public var estimate: SavingsEstimate? {
            item.flatMap { SavingsEstimator(settings: compressionSettings).estimate(for: $0) }
        }

        /// "4K · 1,2 ГБ", "48 Мп · HEIC · 12 МБ".
        public var originalDescription: String? {
            item.map { ComparisonDescription.original($0) }
        }

        /// "1080p · ≈ 180 МБ", "12 Мп · HEIC · ≈ 3 МБ".
        public var resultDescription: String? {
            guard let item else { return nil }
            return ComparisonDescription.result(item, settings: compressionSettings, estimate: estimate)
        }

        /// `false` when the scrubber has moved ahead and the frame is being recomputed.
        public var isFrameCurrent: Bool {
            guard let frames, item?.kind == .video else { return true }
            return abs(frames.time - time) < 0.05
        }
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        case task
        case itemLoaded(MediaItem?)
        case framesLoaded(Result<ComparisonFrames, any Error>)
        case timeCommitted
        case retryButtonTapped
    }

    enum CancelID {
        case item
        case frames
    }

    @Dependency(\.libraryScanner)
    var libraryScanner
    @Dependency(\.analytics)
    var analytics
    @Dependency(\.comparison)
    var comparison

    public init() { }

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding(\.position):
                state.position = min(max(state.position, 0), 1)
                return .none

            case .binding:
                return .none

            case .task:
                if state.item != nil {
                    return state.frames == nil ? loadFrames(&state) : .none
                }
                let id = state.itemID
                return .run { [libraryScanner] send in
                    for await scan in libraryScanner.updates() {
                        if let item = scan.items.first(where: { $0.id == id }) {
                            await send(.itemLoaded(item))
                            return
                        }
                        // The file may still turn up until the scanner finishes.
                        if scan.phase == .upToDate {
                            await send(.itemLoaded(nil))
                            return
                        }
                    }
                }
                .cancellable(id: CancelID.item, cancelInFlight: true)

            case .itemLoaded(let item):
                guard let item else {
                    state.isMissing = true
                    return .none
                }
                state.item = item
                if item.kind == .video {
                    state.time = item.duration / 2
                }
                return loadFrames(&state)

            case .framesLoaded(.success(let frames)):
                state.isLoading = false
                let firstPreview = state.frames == nil
                state.frames = frames
                guard firstPreview, let kind = state.item?.kind else { return .none }
                return .run { [analytics] _ in analytics.log(.comparisonPreviewReady(kind)) }

            case .framesLoaded(.failure(let error)):
                state.isLoading = false
                guard !(error is CancellationError) else { return .none }
                state.errorMessage = CompressionJob.failureMessage(for: error)
                guard let kind = state.item?.kind else { return .none }
                return .run { [analytics] _ in analytics.log(.comparisonPreviewFailed(kind, error: error)) }

            case .timeCommitted:
                guard !state.isFrameCurrent else { return .none }
                return loadFrames(&state)

            case .retryButtonTapped:
                return loadFrames(&state)
            }
        }
    }

    private func loadFrames(_ state: inout State) -> Effect<Action> {
        guard let item = state.item else { return .none }
        state.isLoading = true
        state.errorMessage = nil
        let settings = state.compressionSettings
        let time = state.time
        return .run { [comparison] send in
            await send(.framesLoaded(Result { try await comparison.frames(item, settings, time) }))
        }
        .cancellable(id: CancelID.frames, cancelInFlight: true)
    }
}

enum ComparisonDescription {
    static func original(_ item: MediaItem) -> String {
        let size = item.fileSize.formatted(.byteCount(style: .file))
        switch item.kind {
        case .video:
            return "\(resolution(item.pixelWidth, item.pixelHeight)) · \(size)"
        case .photo:
            return [megapixels(item.pixelWidth, item.pixelHeight), item.photoFormat.flatMap(formatTitle), size]
                .compactMap { $0 }.joined(separator: " · ")
        }
    }

    static func result(_ item: MediaItem, settings: CompressionSettings, estimate: SavingsEstimate?) -> String {
        let size = estimate.map { "≈ \($0.estimatedSize.formatted(.byteCount(style: .file)))" }
        switch item.kind {
        case .video:
            let target = settings.video.target(for: VideoSource(item))
            return [
                target.map { resolution($0.pixelWidth, $0.pixelHeight) },
                target.map { String(localized: $0.codec.title) },
                size,
            ]
            .compactMap { $0 }.joined(separator: " · ")
        case .photo:
            let target = settings.photo.target(for: PhotoSource(item))
            return [target.map { megapixels($0.pixelWidth, $0.pixelHeight) }, "HEIC", size]
                .compactMap { $0 }.joined(separator: " · ")
        }
    }

    static func formatTitle(_ format: PhotoFormat) -> String? {
        switch format {
        case .heic: "HEIC"
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .raw: "RAW"
        case .gif: "GIF"
        case .other: nil
        }
    }

    /// By the short side.
    static func resolution(_ width: Int, _ height: Int) -> String {
        let short = min(width, height)
        switch short {
        case 2100...: return "4K"
        default: return "\(short)p"
        }
    }

    /// Rounded down, as Apple does (8064 × 6048 = 48.8 MP is "48 Мп").
    static func megapixels(_ width: Int, _ height: Int) -> String {
        let value = Double(width * height) / 1_000_000
        return String(localized: "\(Int(value.rounded(.down))) Мп", bundle: .module)
    }
}
