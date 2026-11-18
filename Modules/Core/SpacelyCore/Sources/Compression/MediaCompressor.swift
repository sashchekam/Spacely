import Foundation

/// Common protocol of `PhotoCompressor` and `VideoCompressor`.
///
/// Input is a local copy of the original (already downloaded from iCloud), output is a temporary result file. The
/// original isn't modified. Cancel by cancelling the task: the compressor deletes the partial file and throws
/// `CancellationError`.
public protocol MediaCompressor: Sendable {
    /// - Parameter progress: 0…1, called from any thread.
    func compress(
        _ input: CompressionInput,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionOutcome
}

public struct CompressionInput: Hashable, Sendable {
    public var fileURL: URL
    public var settings: CompressionSettings
    /// Library traits not stored in the file itself (screenshot).
    public var traits: MediaTraits
    /// Video: how Photos assembles it from the file (slow motion); `nil` compresses the file as is.
    public var timeline: VideoTimeline?
    /// `false`: the caller applies the 90% rule and the compressor returns a result of any size. Used for Live Photo
    /// parts, where the rule applies to the pair.
    public var appliesSizeRule: Bool

    public init(
        fileURL: URL,
        settings: CompressionSettings,
        traits: MediaTraits = [],
        timeline: VideoTimeline? = nil,
        appliesSizeRule: Bool = true
    ) {
        self.fileURL = fileURL
        self.settings = settings
        self.traits = traits
        self.timeline = timeline
        self.appliesSizeRule = appliesSizeRule
    }

    public func accepts(originalSize: Int64, resultSize: Int64) -> Bool {
        !appliesSizeRule || CompressionRules.isResultAccepted(originalSize: originalSize, resultSize: resultSize)
    }
}

public enum CompressionOutcome: Hashable, Sendable {
    /// Must be saved to the library and then deleted.
    case compressed(CompressedFile)
    /// The result wasn't smaller than 90% of the original and is already deleted.
    case alreadyOptimal(originalSize: Int64, resultSize: Int64)
}

public struct CompressedFile: Hashable, Sendable {
    public var url: URL
    /// Saved to the library together with the still (`url`).
    public var pairedVideoURL: URL?
    /// Including the paired video.
    public var originalSize: Int64
    public var resultSize: Int64

    public init(url: URL, pairedVideoURL: URL? = nil, originalSize: Int64, resultSize: Int64) {
        self.url = url
        self.pairedVideoURL = pairedVideoURL
        self.originalSize = originalSize
        self.resultSize = resultSize
    }

    public var savedBytes: Int64 { max(0, originalSize - resultSize) }

    public var fileURLs: [URL] { [url] + (pairedVideoURL.map { [$0] } ?? []) }
}

/// The queue shows it in the failures list and keeps going.
public enum CompressionError: Error, Hashable, Sendable {
    case unreadableSource
    /// GIFs and animations.
    case unsupportedFormat
    case encodingFailed(String)
    /// The result is unreadable or has a different duration or frame size.
    case invalidResult(String)
}

/// Files live here from compression until saving to the library; the queue clears the directory at launch so partial
/// files don't pile up after interruptions.
public enum CompressionWorkspace {
    public static var defaultDirectory: URL {
        URL.temporaryDirectory.appending(path: "Compression", directoryHint: .isDirectory)
    }

    /// Creates the directory if needed.
    public static func makeOutputURL(in directory: URL, pathExtension: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: "\(UUID().uuidString).\(pathExtension)")
    }

    public static func fileSize(of url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values.fileSize else { throw CompressionError.unreadableSource }
        return Int64(size)
    }

    public static func removeItem(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
