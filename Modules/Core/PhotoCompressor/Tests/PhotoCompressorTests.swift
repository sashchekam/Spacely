import Foundation
import ImageIO
import SpacelyCore
import TestSupport
import Testing
import UniformTypeIdentifiers

@testable import PhotoCompressor

struct PhotoCompressorTests {
    let directory: URL
    let compressor: PhotoCompressor

    init() throws {
        directory = try MediaFixtures.makeDirectory()
        compressor = PhotoCompressor(outputDirectory: directory.appending(path: "out"))
    }

    @Test("JPEG → HEIC: меньше оригинала, EXIF, GPS, профиль P3 и размер сохраняются")
    func jpegToHEIC() async throws {
        let source = try MediaFixtures.photo(.init(width: 2000, height: 1500, type: .jpeg), in: directory)
        let file = try await compressed(source)

        #expect(file.resultSize < file.originalSize)
        #expect(file.resultSize == (try CompressionWorkspace.fileSize(of: file.url)))
        let result = try Properties(file.url)
        #expect(result.type == .heic)
        #expect(result.width == 2000 && result.height == 1500)
        #expect(result.model == MediaFixtures.cameraModel)
        #expect(result.hasLocation)
        #expect(result.profileName?.contains("P3") == true)
    }

    @Test("Кадр Live Photo: идентификатор пары (MakerApple «17») переносится; без правила 90% результат есть всегда")
    func keepsLivePhotoIdentifier() async throws {
        let identifier = UUID().uuidString
        let source = try MediaFixtures.photo(
            .init(type: .heic, quality: 0.5, livePhotoIdentifier: identifier), in: directory)
        let outcome = try await compressor.compress(
            CompressionInput(fileURL: source, settings: CompressionSettings(), appliesSizeRule: false),
            progress: { _ in })
        guard case .compressed(let file) = outcome else {
            throw TestFailure("Ожидался сжатый файл, получено \(outcome)")
        }
        let result = try #require(CGImageSourceCreateWithURL(file.url as CFURL, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(result, 0, nil) as? [CFString: Any])
        let makerApple = properties[kCGImagePropertyMakerAppleDictionary] as? [String: Any]
        #expect(makerApple?[MediaFixtures.livePhotoMakerAppleKey] as? String == identifier)
    }

    @Test("«Удалять геолокацию» убирает GPS из файла")
    func removesLocation() async throws {
        let source = try MediaFixtures.photo(.init(), in: directory)
        var settings = CompressionSettings()
        settings.removesLocation = true
        let file = try await compressed(source, settings: settings)

        let result = try Properties(file.url)
        #expect(!result.hasLocation)
        #expect(result.model == MediaFixtures.cameraModel)
    }

    @Test("Длинная сторона уменьшается до ограничения с сохранением пропорций")
    func downscales() async throws {
        let source = try MediaFixtures.photo(.init(width: 2000, height: 1500), in: directory)
        var settings = CompressionSettings()
        settings.photo = PhotoSettings(quality: 0.7, maxLongSide: 1000)
        let file = try await compressed(source, settings: settings)

        let result = try Properties(file.url)
        #expect(result.width == 1000)
        #expect(result.height == 750)
    }

    @Test("Ориентация остаётся в метаданных, пиксели не поворачиваются")
    func keepsOrientation() async throws {
        let source = try MediaFixtures.photo(.init(width: 2000, height: 1500, orientation: 6), in: directory)
        var settings = CompressionSettings()
        settings.photo = PhotoSettings(quality: 0.7, maxLongSide: 1000)
        let file = try await compressed(source, settings: settings)

        let result = try Properties(file.url)
        #expect(result.orientation == 6)
        #expect(result.width == 1000 && result.height == 750)
    }

    @Test("Скриншот: качество не ниже 0,8 и исходное разрешение даже в «Максимальном сжатии»")
    func screenshotRule() async throws {
        let source = try MediaFixtures.photo(
            .init(width: 1179, height: 2556, type: .png, content: .screenshot, colorSpace: .sRGB, hasLocation: false),
            in: directory)
        var settings = CompressionSettings(preset: .maximum)
        settings.photo.maxLongSide = 1000
        let file = try await compressed(source, settings: settings, traits: .screenshot)

        let result = try Properties(file.url)
        #expect(result.width == 1179 && result.height == 2556)
        #expect(file.resultSize < file.originalSize / 2)
    }

    @Test("Тот же скриншот без признака сжимается по пресету")
    func photoWithoutScreenshotTrait() async throws {
        let source = try MediaFixtures.photo(
            .init(width: 1179, height: 2556, type: .png, content: .screenshot, hasLocation: false), in: directory)
        var settings = CompressionSettings(preset: .maximum)
        settings.photo.maxLongSide = 1000
        let file = try await compressed(source, settings: settings)

        #expect(try Properties(file.url).height == 1000)
    }

    @Test("Результат не меньше 90% оригинала — «Уже оптимален», файл удалён")
    func alreadyOptimal() async throws {
        let source = try MediaFixtures.photo(.init(type: .heic, quality: 0.4), in: directory)
        let outcome = try await compressor.compress(
            CompressionInput(fileURL: source, settings: CompressionSettings(preset: .highQuality)), progress: { _ in })

        guard case .alreadyOptimal(let originalSize, let resultSize) = outcome else {
            Issue.record("Ожидался «Уже оптимален», получено \(outcome)")
            return
        }
        #expect(Double(resultSize) >= Double(originalSize) * CompressionRules.maximumResultRatio)
        #expect(try outputFiles().isEmpty)
    }

    @Test("GIF не сжимается")
    func gifIsUnsupported() async throws {
        let source = try MediaFixtures.photo(.init(width: 300, height: 200, type: .gif), in: directory)
        await #expect(throws: CompressionError.unsupportedFormat) {
            try await compressor.compress(
                CompressionInput(fileURL: source, settings: CompressionSettings()), progress: { _ in })
        }
        #expect(try outputFiles().isEmpty)
    }

    @Test("Не изображение — ошибка чтения, временных файлов не остаётся")
    func unreadableSource() async throws {
        let source = directory.appending(path: "broken.jpg")
        try Data(repeating: 0x42, count: 4096).write(to: source)
        await #expect(throws: CompressionError.unreadableSource) {
            try await compressor.compress(
                CompressionInput(fileURL: source, settings: CompressionSettings()), progress: { _ in })
        }
        #expect(try outputFiles().isEmpty)
    }

    @Test("Отмена: CancellationError и никаких временных файлов")
    func cancellation() async throws {
        let source = try MediaFixtures.photo(.init(), in: directory)
        let compressor = compressor
        let task = Task {
            try await compressor.compress(
                CompressionInput(fileURL: source, settings: CompressionSettings()), progress: { _ in })
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try outputFiles().isEmpty)
    }

    @Test("Прогресс доходит до 1")
    func reportsProgress() async throws {
        let source = try MediaFixtures.photo(.init(), in: directory)
        let values = LockedValues()
        _ = try await compressor.compress(
            CompressionInput(fileURL: source, settings: CompressionSettings()), progress: { values.append($0) })
        #expect(values.all.first == 0)
        #expect(values.all.last == 1)
    }

    // MARK: - Помощники

    private func compressed(
        _ source: URL,
        settings: CompressionSettings = CompressionSettings(),
        traits: MediaTraits = []
    ) async throws -> CompressedFile {
        let outcome = try await compressor.compress(
            CompressionInput(fileURL: source, settings: settings, traits: traits), progress: { _ in })
        guard case .compressed(let file) = outcome else {
            throw TestFailure("Ожидался сжатый файл, получено \(outcome)")
        }
        return file
    }

    private func outputFiles() throws -> [URL] {
        let url = compressor.outputDirectory
        guard FileManager.default.fileExists(atPath: url.path()) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
    }
}

/// Свойства первого кадра файла.
struct Properties {
    var type: UTType?
    var width: Int
    var height: Int
    var orientation: Int
    var model: String?
    var hasLocation: Bool
    var profileName: String?

    init(_ url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { throw TestFailure("Не читается \(url.lastPathComponent)") }
        type = CGImageSourceGetType(source).flatMap { UTType($0 as String) }
        width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        model = tiff?[kCGImagePropertyTIFFModel] as? String
        hasLocation = properties[kCGImagePropertyGPSDictionary] != nil
        profileName = properties[kCGImagePropertyProfileName] as? String
    }
}
