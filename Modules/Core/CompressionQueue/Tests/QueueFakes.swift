import Foundation
import SpacelyCore
import TestSupport
import Testing

@testable import CompressionQueue

/// Галерея, компрессор и запись в памяти: поведение каждого файла задаёт тест.
///
/// Загрузчик кладёт во временный файл `localIdentifier` — по нему компрессор узнаёт, какой файл сжимает.
/// В парное видео Live Photo — `localIdentifier` с суффиксом `pairedVideoSuffix`.
final class FakeMedia: @unchecked Sendable {
    static let pairedVideoSuffix = "#video"
    /// Композиция, которую загрузчик отдаёт для замедленных видео: середина растянута вчетверо.
    static let slowMotionTimeline = VideoTimeline(tracks: [
        VideoTimeline.Track(
            sourceTrackID: 1,
            segments: [
                .init(
                    source: .init(start: .init(value: 0, timescale: 600), duration: .init(value: 600, timescale: 600)),
                    target: .init(start: .init(value: 0, timescale: 600), duration: .init(value: 600, timescale: 600))),
                .init(
                    source: .init(
                        start: .init(value: 600, timescale: 600), duration: .init(value: 600, timescale: 600)),
                    target: .init(
                        start: .init(value: 600, timescale: 600), duration: .init(value: 2400, timescale: 600))),
            ])
    ])

    struct Behavior {
        /// Оригинал только в iCloud: без `allowsDownload` — `downloadRequired`.
        var isInCloud = false
        /// Файла нет в галерее — `assetNotFound`.
        var isMissing = false
        /// Результат не меньше 90% оригинала.
        var isAlreadyOptimal = false
        /// Сколько первых попыток сжатия упадут с ошибкой кодирования.
        var failures = 0
        /// Компрессор ждёт `release(_:)` (или отмены) перед завершением.
        var isGated = false
    }

    struct Load: Equatable {
        var id: String
        var allowsDownload: Bool
    }

    struct Calls {
        var loads: [Load] = []
        /// Начатые сжатия (по одному на попытку).
        var compressions: [String] = []
        var saves: [SaveRequest] = []
        var deletions: [[String]] = []
        /// Признаки, которые компрессор получил для файла.
        var traits: [String: MediaTraits] = [:]
        /// Композиции, которые компрессор получил для файла.
        var timelines: [String: VideoTimeline] = [:]
    }

    private let lock = NSLock()
    private let items: [String: MediaItem]
    private var behaviors: [String: Behavior]
    private var _calls = Calls()
    private var running: [MediaKind: Int] = [:]
    private var maxRunning: [MediaKind: Int] = [:]
    private var _declinesDeletion = false

    init(_ items: [MediaItem], behaviors: [String: Behavior] = [:]) {
        self.items = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        self.behaviors = behaviors
    }

    var calls: Calls { lock.withLock { _calls } }

    func runningCount(_ kind: MediaKind) -> Int { lock.withLock { running[kind, default: 0] } }
    func maxRunningCount(_ kind: MediaKind) -> Int { lock.withLock { maxRunning[kind, default: 0] } }

    func compressionCount(_ id: String) -> Int { calls.compressions.filter { $0 == id }.count }
    func loadCount(_ id: String) -> Int { calls.loads.filter { $0.id == id }.count }

    var declinesDeletion: Bool {
        get { lock.withLock { _declinesDeletion } }
        set { lock.withLock { _declinesDeletion = newValue } }
    }

    /// Открыть «шлагбаум» сжатия файла.
    func release(_ ids: String...) {
        lock.withLock {
            for id in ids {
                behaviors[id, default: Behavior()].isGated = false
            }
        }
    }

    func releaseAll() {
        lock.withLock {
            for id in behaviors.keys {
                behaviors[id]?.isGated = false
            }
        }
    }

    fileprivate func behavior(_ id: String) -> Behavior { lock.withLock { behaviors[id] ?? Behavior() } }
    fileprivate func item(_ id: String) -> MediaItem? { items[id] }
    fileprivate func record(_ change: (inout Calls) -> Void) { lock.withLock { change(&_calls) } }

    fileprivate func compressionStarted(_ id: String, traits: MediaTraits, timeline: VideoTimeline?) {
        lock.withLock {
            _calls.compressions.append(id)
            _calls.traits[id] = traits
            _calls.timelines[id] = timeline
            let kind = items[id]?.kind ?? .photo
            running[kind, default: 0] += 1
            maxRunning[kind] = max(maxRunning[kind, default: 0], running[kind, default: 0])
        }
    }

    fileprivate func compressionEnded(_ id: String) {
        lock.withLock { running[items[id]?.kind ?? .photo, default: 0] -= 1 }
    }

    /// `true` — эта попытка должна упасть.
    fileprivate func consumeFailure(_ id: String) -> Bool {
        lock.withLock {
            guard let failures = behaviors[id]?.failures, failures > 0 else { return false }
            behaviors[id]?.failures = failures - 1
            return true
        }
    }

    func services(
        outputDirectory: URL,
        activity: FakeActivity,
        diskSpace: DiskSpaceProvider = .fixed(1_000_000_000_000),
        thermal: ThermalMonitor = .normal
    ) -> CompressionQueue.Services {
        CompressionQueue.Services(
            photoCompressor: FakeCompressor(media: self, outputDirectory: outputDirectory),
            videoCompressor: FakeCompressor(media: self, outputDirectory: outputDirectory),
            loader: FakeLoader(media: self),
            writer: FakeWriter(media: self),
            activity: activity,
            diskSpace: diskSpace,
            thermal: thermal
        )
    }
}

private struct FakeLoader: OriginalLoader {
    let media: FakeMedia

    func loadOriginal(
        of assetID: String, into directory: URL, allowsDownload: Bool, includesPairedVideo: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> LoadedOriginal {
        try Task.checkCancellation()
        media.record { $0.loads.append(FakeMedia.Load(id: assetID, allowsDownload: allowsDownload)) }
        let behavior = media.behavior(assetID)
        guard !behavior.isMissing, let item = media.item(assetID) else { throw LibraryError.assetNotFound }
        if behavior.isInCloud {
            guard allowsDownload else { throw LibraryError.downloadRequired }
            progress(0.5)
            progress(1)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(UUID().uuidString).\(item.kind == .video ? "mov" : "jpeg")")
        try Data(assetID.utf8).write(to: url)
        var pairedVideoURL: URL?
        if includesPairedVideo, item.hasPairedVideo {
            let videoURL = directory.appending(path: "\(UUID().uuidString).mov")
            try Data((assetID + FakeMedia.pairedVideoSuffix).utf8).write(to: videoURL)
            pairedVideoURL = videoURL
        }
        let timeline = item.traits.contains(.slowMotion) ? FakeMedia.slowMotionTimeline : nil
        return LoadedOriginal(fileURL: url, pairedVideoURL: pairedVideoURL, timeline: timeline)
    }
}

private struct FakeCompressor: MediaCompressor {
    let media: FakeMedia
    let outputDirectory: URL

    func compress(
        _ input: CompressionInput, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome {
        let content = String(decoding: try Data(contentsOf: input.fileURL), as: UTF8.self)
        let isPairedVideo = content.hasSuffix(FakeMedia.pairedVideoSuffix)
        let id = isPairedVideo ? String(content.dropLast(FakeMedia.pairedVideoSuffix.count)) : content
        let item = try #require(media.item(id))
        // Размер того, что сжимается: парное видео, кадр Live Photo без видео или файл целиком.
        let originalSize = isPairedVideo ? item.pairedVideoSize : item.primaryFileSize
        media.compressionStarted(content, traits: input.traits, timeline: input.timeline)
        defer { media.compressionEnded(content) }
        progress(0.5)
        while media.behavior(id).isGated {
            try await Task.sleep(for: .milliseconds(5))
        }
        try Task.checkCancellation()
        if media.consumeFailure(id) {
            throw CompressionError.encodingFailed("тестовая ошибка")
        }
        let isAlreadyOptimal = media.behavior(id).isAlreadyOptimal
        if isAlreadyOptimal, input.appliesSizeRule {
            return .alreadyOptimal(originalSize: originalSize, resultSize: originalSize)
        }
        let url = try CompressionWorkspace.makeOutputURL(
            in: outputDirectory, pathExtension: item.kind == .video || isPairedVideo ? "mov" : "heic")
        try Data("сжатый \(content)".utf8).write(to: url)
        progress(1)
        // Без правила 90% «несжимаемый» файл возвращается того же размера.
        let resultSize = isAlreadyOptimal ? originalSize : originalSize / 4
        return .compressed(CompressedFile(url: url, originalSize: originalSize, resultSize: resultSize))
    }
}

private struct FakeWriter: MediaLibraryWriter {
    let media: FakeMedia

    func save(_ request: SaveRequest) async throws -> String {
        try Task.checkCancellation()
        media.record { $0.saves.append(request) }
        let files = [request.fileURL] + (request.pairedVideoURL.map { [$0] } ?? [])
        guard files.allSatisfy({ FileManager.default.fileExists(atPath: $0.path()) }) else {
            throw LibraryError.saveFailed("нет файла")
        }
        // Как `shouldMoveFile`: файлы переезжают в галерею.
        for file in files {
            try FileManager.default.removeItem(at: file)
        }
        return "result-\(request.originalAssetID)"
    }

    func deleteAssets(withIDs ids: [String]) async throws {
        media.record { $0.deletions.append(ids) }
        if media.declinesDeletion {
            throw LibraryError.deletionDeclined
        }
    }
}

/// Фон и автоблокировка: тест сам «забирает время» и «возвращает приложение».
final class FakeActivity: QueueActivity, @unchecked Sendable {
    private let lock = NSLock()
    private var _begins = 0
    private var _ends = 0
    private var _lastUpdate: (completed: Int, total: Int)?
    private var onExpiration: (@Sendable () -> Void)?
    private var foreground: [AsyncStream<Void>.Continuation] = []

    var begins: Int { lock.withLock { _begins } }
    var ends: Int { lock.withLock { _ends } }
    var lastUpdate: (completed: Int, total: Int)? { lock.withLock { _lastUpdate } }

    func begin(onExpiration: @escaping @Sendable () -> Void) {
        lock.withLock {
            _begins += 1
            self.onExpiration = onExpiration
        }
    }

    func update(completed: Int, total: Int, fraction: Double) {
        lock.withLock { _lastUpdate = (completed, total) }
    }

    func end() {
        lock.withLock {
            _ends += 1
            onExpiration = nil
        }
    }

    func foregroundEvents() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        lock.withLock { foreground.append(continuation) }
        return stream
    }

    /// Система забрала время в фоне.
    func expire() {
        let handler = lock.withLock { onExpiration }
        handler?()
    }

    /// Пользователь вернулся в приложение.
    func becomeActive() {
        for continuation in lock.withLock({ foreground }) {
            continuation.yield()
        }
    }
}

/// Перегрев, которым управляет тест.
final class FakeThermal: @unchecked Sendable {
    private let lock = NSLock()
    private var overheated: Bool
    private var continuations: [AsyncStream<Bool>.Continuation] = []

    init(overheated: Bool = false) {
        self.overheated = overheated
    }

    var monitor: ThermalMonitor {
        ThermalMonitor(
            isOverheated: { self.lock.withLock { self.overheated } },
            changes: {
                let (stream, continuation) = AsyncStream.makeStream(of: Bool.self)
                self.lock.withLock { self.continuations.append(continuation) }
                return stream
            }
        )
    }

    func set(overheated: Bool) {
        let continuations = lock.withLock {
            self.overheated = overheated
            return self.continuations
        }
        for continuation in continuations {
            continuation.yield(overheated)
        }
    }
}

// MARK: - Ожидание

extension CompressionQueue {
    /// Первое состояние, для которого выполняется условие.
    func state(
        timeout: Duration = .seconds(10),
        where predicate: @escaping @Sendable (CompressionQueueState) -> Bool
    ) async throws -> CompressionQueueState {
        let updates = updates()
        return try await withThrowingTaskGroup(of: CompressionQueueState?.self) { group in
            group.addTask {
                for await state in updates where predicate(state) {
                    return state
                }
                return nil
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                return nil
            }
            let first = try await group.next() ?? nil
            group.cancelAll()
            guard let first else { throw TestFailure("Очередь не пришла в нужное состояние за \(timeout)") }
            return first
        }
    }
}

/// Ждёт, пока условие станет истинным (опрос раз в 5 мс).
func eventually(
    timeout: Duration = .seconds(10), _ description: String, _ condition: () async throws -> Bool
) async throws {
    let deadline = ContinuousClock.now + timeout
    while try await !condition() {
        guard ContinuousClock.now < deadline else { throw TestFailure("Не дождались: \(description)") }
        try await Task.sleep(for: .milliseconds(5))
    }
}
