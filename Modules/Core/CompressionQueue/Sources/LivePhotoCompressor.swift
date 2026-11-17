import Foundation
import SpacelyCore

/// Live Photo: кадр и парное видео сжимаются по отдельности и сохраняются парой одним ассетом.
///
/// Части сжимаются без правила 90% — оно применяется к паре целиком: если пара почти не уменьшилась,
/// результат отбрасывается («Уже оптимален»). Части пары берутся сжатыми всегда, а не «какая меньше»:
/// так из обеих удаляется геолокация, если её просили удалить. Идентификатор пары переносят компрессоры
/// вместе с метаданными (`MakerApple` в кадре, `content.identifier` и момент кадра в видео).
struct LivePhotoCompressor: Sendable {
    var photo: any MediaCompressor
    var video: any MediaCompressor

    /// Доля прогресса на кадр: видео кодируется дольше.
    static let photoShare = 0.2

    func compress(
        photoURL: URL,
        pairedVideoURL: URL,
        settings: CompressionSettings,
        traits: MediaTraits,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome {
        let photoFile = try await Self.file(
            from: photo.compress(
                CompressionInput(fileURL: photoURL, settings: settings, traits: traits, appliesSizeRule: false),
                progress: { progress($0 * Self.photoShare) }))
        let videoFile: CompressedFile
        do {
            try Task.checkCancellation()
            videoFile = try await Self.file(
                from: video.compress(
                    CompressionInput(fileURL: pairedVideoURL, settings: settings, appliesSizeRule: false),
                    progress: { progress(Self.photoShare + $0 * (1 - Self.photoShare)) }))
        } catch {
            CompressionWorkspace.removeItem(at: photoFile.url)
            throw error
        }

        let originalSize = photoFile.originalSize + videoFile.originalSize
        let resultSize = photoFile.resultSize + videoFile.resultSize
        guard CompressionRules.isResultAccepted(originalSize: originalSize, resultSize: resultSize) else {
            CompressionWorkspace.removeItem(at: photoFile.url)
            CompressionWorkspace.removeItem(at: videoFile.url)
            return .alreadyOptimal(originalSize: originalSize, resultSize: resultSize)
        }
        return .compressed(
            CompressedFile(
                url: photoFile.url, pairedVideoURL: videoFile.url, originalSize: originalSize, resultSize: resultSize))
    }

    /// Без правила 90% компрессор всегда отдаёт файл.
    private static func file(from outcome: CompressionOutcome) throws -> CompressedFile {
        guard case .compressed(let file) = outcome else {
            throw CompressionError.invalidResult("Часть Live Photo не сжата")
        }
        return file
    }
}
