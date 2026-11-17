import ComposableArchitecture
import Foundation
import SpacelyCore

/// Сравнение до/после: оригинал слева от разделителя, результат сжатия справа, зум до 100%.
///
/// Результат — то, что сделает очередь с настройками пользователя по умолчанию; у видео — кадр короткого
/// фрагмента вокруг выбранного момента (`ComparisonClient`). Прогноз размера — как в списке («≈»).
@Reducer
public struct ComparisonFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// `PHAsset.localIdentifier` сравниваемого файла.
        public var itemID: String
        /// `nil` — сканер ещё не отдал файл.
        public var item: MediaItem?
        public var frames: ComparisonFrames?
        public var isLoading = false
        /// Файла нет в галерее (удалён или вне ограниченного доступа).
        public var isMissing = false
        public var errorMessage: String?
        /// Положение разделителя, 0…1: левее — оригинал.
        public var position = 0.5
        /// Выбранный момент видео, с. Кадр пересчитывается, когда пользователь отпускает шкалу.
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

        /// Прогноз для всего файла с настройками по умолчанию.
        public var estimate: SavingsEstimate? {
            item.flatMap { SavingsEstimator(settings: compressionSettings).estimate(for: $0) }
        }

        /// «4K · 1,2 ГБ», «48 Мп · HEIC · 12 МБ».
        public var originalDescription: String? {
            item.map { ComparisonDescription.original($0) }
        }

        /// «1080p · ≈ 180 МБ», «12 Мп · HEIC · ≈ 3 МБ».
        public var resultDescription: String? {
            guard let item else { return nil }
            return ComparisonDescription.result(item, settings: compressionSettings, estimate: estimate)
        }

        /// Кадр показывает выбранный момент — иначе шкала «убежала» вперёд и кадр пересчитывается.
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
        /// Пользователь отпустил шкалу видео — пора сжать фрагмент в новом месте.
        case timeCommitted
        case retryButtonTapped
    }

    enum CancelID {
        case item
        case frames
    }

    @Dependency(\.libraryScanner)
    var libraryScanner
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
                        // Пока сканер не дошёл до конца, файл может найтись позже.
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
                state.frames = frames
                return .none

            case .framesLoaded(.failure(let error)):
                state.isLoading = false
                guard !(error is CancellationError) else { return .none }
                state.errorMessage = CompressionJob.failureMessage(for: error)
                return .none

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

/// Подписи «Оригинал» и «После сжатия».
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

    /// «4K», «1080p», «720p» — по короткой стороне.
    static func resolution(_ width: Int, _ height: Int) -> String {
        let short = min(width, height)
        switch short {
        case 2100...: return "4K"
        default: return "\(short)p"
        }
    }

    /// «12 Мп», «48 Мп» — с округлением вниз, как у Apple (8064 × 6048 = 48,8 Мп — «48 Мп»).
    static func megapixels(_ width: Int, _ height: Int) -> String {
        let value = Double(width * height) / 1_000_000
        return String(localized: "\(Int(value.rounded(.down))) Мп", bundle: .module)
    }
}
