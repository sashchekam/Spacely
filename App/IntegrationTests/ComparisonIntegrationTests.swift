import CompressionQueue
import Foundation
import PhotoCompressor
import PhotoLibrary
import SpacelyCore
import TestSupport
import Testing
import VideoCompressor

@Suite(.serialized, .timeLimit(.minutes(2)))
struct ComparisonIntegrationTests {
    let directory: URL
    let renderer: ComparisonRenderer

    init() throws {
        try TestLibrary.requireFullAccess()
        directory = try MediaFixtures.makeDirectory()
        let workspace = directory.appending(path: "Comparison", directoryHint: .isDirectory)
        renderer = ComparisonRenderer(
            loader: PhotoKitOriginalLoader(), photoCompressor: PhotoCompressor(outputDirectory: workspace),
            videoCompressor: VideoCompressor(outputDirectory: workspace), workspace: workspace)
    }

    func item(_ id: String) async throws -> MediaItem {
        try #require(await PhotoKitLibrary().items(for: [id]).first)
    }

    @Test func photoFramesHaveSameSizeAndOrientation() async throws {
        // Portrait shot: pixels are stored landscape, the rotation is in EXIF.
        let file = try MediaFixtures.photo(.init(width: 1600, height: 1200, orientation: 6), in: directory)
        let id = try await TestLibrary.createAsset(
            from: file, kind: .photo, options: .init(originalFilename: "IMG_0200.JPG"))

        let frames = try await renderer.frames(for: try await item(id), settings: CompressionSettings(), at: 0)

        #expect(frames.original.width == 1200 && frames.original.height == 1600)
        #expect(frames.compressed.width == 1200 && frames.compressed.height == 1600)
        #expect(leftoverFiles().isEmpty)
    }

    @Test func videoFrameComesFromFragmentAroundMoment() async throws {
        let file = try await MediaFixtures.video(.init(duration: 6, codec: .h264), in: directory)
        let id = try await TestLibrary.createAsset(
            from: file, kind: .video, options: .init(originalFilename: "IMG_0201.MOV"))
        var settings = CompressionSettings()
        settings.apply(.maximum)

        let frames = try await renderer.frames(for: try await item(id), settings: settings, at: 4)

        #expect(frames.time == 4)
        #expect(frames.original.width == 1280 && frames.original.height == 720)
        // "Maximum compression" is capped at 720p: the frame comes from the compressed clip, not the original.
        #expect(frames.compressed.width == 1280 && frames.compressed.height == 720)
        #expect(leftoverFiles().isEmpty)
    }

    func leftoverFiles() -> [URL] {
        let workspace = directory.appending(path: "Comparison", directoryHint: .isDirectory)
        return FileManager.default.enumerator(at: workspace, includingPropertiesForKeys: nil)?
            .allObjects.compactMap { $0 as? URL }.filter { !$0.hasDirectoryPath } ?? []
    }
}
