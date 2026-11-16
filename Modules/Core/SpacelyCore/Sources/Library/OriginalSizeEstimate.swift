import Foundation

extension CompressionTuning {
    /// Запасная оценка размера оригинала по длительности, разрешению и типу — когда `FileSizeProvider`
    /// не смог прочитать размер ресурса. `nil` — оценить нечем (нет кадра или длительности видео).
    ///
    /// Видео: типичный битрейт iPhone (HEVC, 30 кадр/с) для этого кадра × длительность.
    /// Фото: байт на пиксель по формату × число пикселей.
    public func estimatedOriginalSize(
        kind: MediaKind,
        photoFormat: PhotoFormat?,
        pixelWidth: Int,
        pixelHeight: Int,
        duration: TimeInterval
    ) -> Int64? {
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }
        let pixels = Double(pixelWidth * pixelHeight)
        switch kind {
        case .video:
            guard duration > 0 else { return nil }
            let referencePixels = Double(1920 * 1080)
            let bitrate = Double(fallbackVideoBitrate) * pow(pixels / referencePixels, bitrateResolutionExponent)
            return Int64((bitrate * duration / 8).rounded())
        case .photo:
            let bytesPerPixel = fallbackPhotoBytesPerPixel[photoFormat ?? .other] ?? 0.5
            return Int64((pixels * bytesPerPixel).rounded())
        }
    }
}
