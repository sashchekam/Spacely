import Foundation

extension CompressionTuning {
    /// Fallback estimate when `FileSizeProvider` couldn't read the resource size; `nil` if there's nothing to go on (no
    /// frame or video duration).
    ///
    /// Video: a typical iPhone bitrate (HEVC, 30 fps) for this frame × duration. Photo: bytes per pixel for the format
    /// × pixel count.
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
