import Foundation
import SpacelyCore

/// The still and the paired video are compressed separately and saved as one asset.
///
/// The 90% rule applies to the pair as a whole, not to its parts. Both parts are always taken compressed (not
/// "whichever is smaller"), so location is stripped from both when requested. Compressors carry the pair identifier
/// over with the metadata (`MakerApple` in the still, `content.identifier` and the still time in the video).
struct LivePhotoCompressor: Sendable {
    var photo: any MediaCompressor
    var video: any MediaCompressor

    /// Video encoding takes longer.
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

    /// Without the 90% rule the compressor always returns a file.
    private static func file(from outcome: CompressionOutcome) throws -> CompressedFile {
        guard case .compressed(let file) = outcome else {
            throw CompressionError.invalidResult("Часть Live Photo не сжата")
        }
        return file
    }
}
