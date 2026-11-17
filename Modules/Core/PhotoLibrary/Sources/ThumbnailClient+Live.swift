import Photos
import SpacelyCore
import UIKit

extension ThumbnailClient {
    /// Превью через `PHCachingImageManager`: быстрый формат, при необходимости — загрузка из iCloud.
    public static func live() -> Self {
        let manager = PHCachingImageManager()
        manager.allowsCachingHighQualityImages = false
        return Self(
            image: { assetID, pixelSize in
                guard
                    let asset = PHAsset.fetchAssets(withLocalIdentifiers: [assetID], options: nil).firstObject
                else { return nil }
                let image = await ThumbnailRequest(manager: manager).image(for: asset, pixelSize: pixelSize)
                return image.flatMap(Self.upright)
            }
        )
    }

    /// `PHImageManager` иногда отдаёт картинку с ориентацией в `UIImage`, а не в пикселях.
    private static func upright(_ image: UIImage) -> CGImage? {
        guard image.imageOrientation != .up else { return image.cgImage }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format)
            .image { _ in image.draw(at: .zero) }
            .cgImage
    }
}

/// Один запрос превью с отменой: `requestImage` возвращает идентификатор, по которому запрос отменяется.
private final class ThumbnailRequest: @unchecked Sendable {
    private let manager: PHCachingImageManager
    private let lock = NSLock()
    private var requestID: PHImageRequestID?
    private var isCancelled = false

    init(manager: PHCachingImageManager) {
        self.manager = manager
    }

    func image(for asset: PHAsset, pixelSize: CGSize) async -> UIImage? {
        let options = PHImageRequestOptions()
        // Одна выдача: без предварительной размытой копии.
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
                lock.lock()
                defer { lock.unlock() }
                guard !isCancelled else {
                    continuation.resume(returning: nil)
                    return
                }
                requestID = manager.requestImage(
                    for: asset, targetSize: pixelSize, contentMode: .aspectFill, options: options
                ) { image, _ in
                    continuation.resume(returning: image)
                }
            }
        } onCancel: {
            lock.lock()
            defer { lock.unlock() }
            isCancelled = true
            if let requestID {
                manager.cancelImageRequest(requestID)
            }
        }
    }
}
