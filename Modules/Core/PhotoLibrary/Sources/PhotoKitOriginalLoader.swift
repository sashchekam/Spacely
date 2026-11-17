import AVFoundation
import Foundation
import Photos
import SpacelyCore
import UniformTypeIdentifiers
import os

/// Оригинал из галереи во временную папку — вход компрессора.
///
/// - Фото: ресурс текущей версии (с правками — `fullSizePhoto`) через `PHAssetResourceManager.requestData`,
///   данные пишутся в файл по частям.
///   У Live Photo — и парное видео текущей версии тем же способом.
/// - Видео: `PHImageManager.requestAVAsset` (текущая версия) и копия файла. На APFS `copyItem` клонирует
///   файл, поэтому локальное видео места почти не занимает; из iCloud оно сначала загружается в «Фото».
///   Замедленное видео «Фото» отдают композицией: копируется её файл, а сама композиция описывается
///   `VideoTimeline` — компрессор соберёт её заново.
///
/// Отмена задачи отменяет запрос PhotoKit, недописанные копии удаляются.
public struct PhotoKitOriginalLoader: OriginalLoader {
    public init() { }

    public func loadOriginal(
        of assetID: String,
        into directory: URL,
        allowsDownload: Bool,
        includesPairedVideo: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> LoadedOriginal {
        try Task.checkCancellation()
        guard let asset = Self.asset(withID: assetID) else { throw LibraryError.assetNotFound }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            switch asset.mediaType {
            case .image:
                return try await loadPhoto(
                    asset, into: directory, allowsDownload: allowsDownload,
                    includesPairedVideo: includesPairedVideo, progress: progress)
            case .video:
                return try await loadVideo(asset, into: directory, allowsDownload: allowsDownload, progress: progress)
            default:
                throw CompressionError.unsupportedFormat
            }
        } catch {
            throw Self.loadError(error)
        }
    }

    /// Ассет по `localIdentifier`, включая скрытые и файлы общих альбомов.
    static func asset(withID id: String) -> PHAsset? {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared]
        return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: options).firstObject
    }
}

// MARK: - Фото

extension PhotoKitOriginalLoader {
    /// Ресурс текущей версии фото: отрисованная правка, иначе оригинал.
    ///
    /// Сканер считает размер по оригиналу (`AssetMetadata.primaryResource`), а сжимается то, что видит
    /// пользователь: правки «впекаются» в результат.
    static func currentPhotoResourceType(among types: [PHAssetResourceType]) -> PHAssetResourceType? {
        [.fullSizePhoto, .photo, .alternatePhoto].first(where: types.contains)
    }

    /// Парное видео текущей версии Live Photo: отрисованное с правками, иначе оригинал.
    ///
    /// `nil` — это не Live Photo или Live выключен в правке: «Фото» показывают статичный кадр,
    /// и результат тоже будет статичным.
    static func currentPairedVideoResourceType(
        among types: [PHAssetResourceType], playsAsLivePhoto: Bool
    ) -> PHAssetResourceType? {
        guard playsAsLivePhoto else { return nil }
        return [.fullSizePairedVideo, .pairedVideo].first(where: types.contains)
    }

    private func loadPhoto(
        _ asset: PHAsset,
        into directory: URL,
        allowsDownload: Bool,
        includesPairedVideo: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> LoadedOriginal {
        let resources = PHAssetResource.assetResources(for: asset)
        let types = resources.map(\.type)
        guard let type = Self.currentPhotoResourceType(among: types),
            let photo = resources.first(where: { $0.type == type })
        else { throw LibraryError.loadFailed("У фото нет файла изображения") }
        let pairedVideo =
            includesPairedVideo
            ? Self.currentPairedVideoResourceType(among: types, playsAsLivePhoto: asset.playbackStyle == .livePhoto)
                .flatMap { videoType in resources.first { $0.type == videoType } }
            : nil

        // Загрузка из iCloud: кадр — первая половина прогресса, видео — вторая.
        let photoShare = pairedVideo == nil ? 1.0 : 0.5
        let photoURL = try await Self.copy(
            photo, into: directory, allowsDownload: allowsDownload, progress: { progress($0 * photoShare) })
        guard let pairedVideo else { return LoadedOriginal(fileURL: photoURL) }
        do {
            let videoURL = try await Self.copy(
                pairedVideo, into: directory, allowsDownload: allowsDownload,
                progress: { progress(photoShare + $0 * (1 - photoShare)) })
            return LoadedOriginal(fileURL: photoURL, pairedVideoURL: videoURL)
        } catch {
            try? FileManager.default.removeItem(at: photoURL)
            throw error
        }
    }

    /// Копия ресурса в `directory` с расширением по его типу.
    private static func copy(
        _ resource: PHAssetResource,
        into directory: URL,
        allowsDownload: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let pathExtension =
            UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension
            ?? URL(filePath: resource.originalFilename).pathExtension
        let url = directory.appending(path: "\(UUID().uuidString).\(pathExtension)")
        do {
            try await write(resource, to: url, allowsDownload: allowsDownload, progress: progress)
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    /// `requestData` вместо `writeData`: у него есть отмена.
    private static func write(
        _ resource: PHAssetResource,
        to url: URL,
        allowsDownload: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard FileManager.default.createFile(atPath: url.path(), contents: nil) else {
            throw LibraryError.loadFailed("Не удалось создать временный файл")
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }

        let manager = PHAssetResourceManager.default()
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = allowsDownload
        options.progressHandler = { progress($0) }

        let request = PhotoKitRequest { manager.cancelDataRequest($0) }
        // Ошибка записи (например, кончилось место) останавливает запрос и заменяет его ошибку.
        let writeError = OSAllocatedUnfairLock<(any Error)?>(initialState: nil)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let id = manager.requestData(
                    for: resource, options: options,
                    dataReceivedHandler: { data in
                        do {
                            try handle.write(contentsOf: data)
                        } catch {
                            writeError.withLock { $0 = error }
                            request.cancel()
                        }
                    },
                    completionHandler: { error in
                        if let error = writeError.withLock({ $0 }) {
                            continuation.resume(throwing: error)
                        } else if request.isCancelled {
                            continuation.resume(throwing: CancellationError())
                        } else if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume()
                        }
                    })
                request.started(id)
            }
        } onCancel: {
            request.cancel()
        }
        try handle.synchronize()
    }
}

// MARK: - Видео

extension PhotoKitOriginalLoader {
    private func loadVideo(
        _ asset: PHAsset,
        into directory: URL,
        allowsDownload: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> LoadedOriginal {
        let manager = PHImageManager.default()
        let options = PHVideoRequestOptions()
        options.version = .current
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = allowsDownload
        options.progressHandler = { value, _, _, _ in progress(value) }

        let request = PhotoKitRequest { manager.cancelImageRequest($0) }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<LoadedOriginal, any Error>) in
                let id = manager.requestAVAsset(forVideo: asset, options: options) { avAsset, _, info in
                    if request.isCancelled || (info?[PHImageCancelledKey] as? Bool) == true {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    guard let avAsset else {
                        continuation.resume(throwing: Self.videoRequestError(info, allowsDownload: allowsDownload))
                        return
                    }
                    let source: URL
                    let timeline: VideoTimeline?
                    if let urlAsset = avAsset as? AVURLAsset {
                        source = urlAsset.url
                        timeline = nil
                    } else if let composition = avAsset as? AVComposition,
                        let described = VideoTimeline.described(composition)
                    {
                        // Замедленное видео: композиция над одним файлом с растянутым участком.
                        source = described.sourceURL
                        timeline = described.timeline
                    } else {
                        continuation.resume(throwing: CompressionError.unsupportedFormat)
                        return
                    }
                    // Копируем на глобальной очереди: без клона APFS копия большого видео займёт секунды.
                    // Пока идёт копия, ассет держит доступ песочницы к файлу «Фото».
                    // `AVAsset` неизменяем; держим его только ради доступа к файлу на время копии.
                    nonisolated(unsafe) let retained = avAsset
                    DispatchQueue.global(qos: .userInitiated).async {
                        let result = Result {
                            try withExtendedLifetime(retained) {
                                LoadedOriginal(fileURL: try Self.copy(source, into: directory), timeline: timeline)
                            }
                        }
                        continuation.resume(with: result)
                    }
                }
                request.started(id)
            }
        } onCancel: {
            request.cancel()
        }
    }

    private static func copy(_ source: URL, into directory: URL) throws -> URL {
        let pathExtension = source.pathExtension.isEmpty ? "mov" : source.pathExtension
        let destination = directory.appending(path: "\(UUID().uuidString).\(pathExtension)")
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    private static func videoRequestError(_ info: [AnyHashable: Any]?, allowsDownload: Bool) -> any Error {
        if let error = info?[PHImageErrorKey] as? any Error {
            return error
        }
        if !allowsDownload, (info?[PHImageResultIsInCloudKey] as? Bool) == true {
            return LibraryError.downloadRequired
        }
        return LibraryError.loadFailed("«Фото» не отдали видео")
    }
}

// MARK: - Ошибки

extension PhotoKitOriginalLoader {
    /// Приводит ошибки PhotoKit и файловой системы к `LibraryError`; отмена и ошибки компрессора — как есть.
    static func loadError(_ error: any Error) -> any Error {
        switch error {
        case is CancellationError, is LibraryError, is CompressionError:
            return error
        default:
            let nsError = error as NSError
            if nsError.domain == PHPhotosError.errorDomain {
                switch nsError.code {
                case PHPhotosError.Code.networkAccessRequired.rawValue: return LibraryError.downloadRequired
                case PHPhotosError.Code.userCancelled.rawValue: return CancellationError()
                default: break
                }
            }
            if nsError.domain == NSCocoaErrorDomain, nsError.code == NSUserCancelledError {
                return CancellationError()
            }
            return LibraryError.loadFailed(error.localizedDescription)
        }
    }
}

/// Запрос PhotoKit, который можно отменить из `withTaskCancellationHandler`.
///
/// Отмена может прийти раньше, чем PhotoKit вернёт ID запроса, — тогда запрос отменяется сразу после старта.
final class PhotoKitRequest: Sendable {
    private struct State {
        var id: Int32?
        var isCancelled = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let cancelRequest: @Sendable (Int32) -> Void

    init(cancel: @escaping @Sendable (Int32) -> Void) {
        self.cancelRequest = cancel
    }

    var isCancelled: Bool {
        state.withLock(\.isCancelled)
    }

    func started(_ id: Int32) {
        let cancelNow = state.withLock { state in
            state.id = id
            return state.isCancelled
        }
        if cancelNow { cancelRequest(id) }
    }

    func cancel() {
        let id = state.withLock { state in
            let shouldCancel = !state.isCancelled
            state.isCancelled = true
            return shouldCancel ? state.id : nil
        }
        if let id { cancelRequest(id) }
    }
}
