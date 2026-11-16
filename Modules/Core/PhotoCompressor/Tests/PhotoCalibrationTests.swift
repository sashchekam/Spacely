import Foundation
import ImageIO
import SpacelyCore
import TestSupport
import Testing
import UniformTypeIdentifiers

@testable import PhotoCompressor

/// Калибровка прогноза для фото на реальных файлах (`scripts/sim.sh calibrate`); в обычном прогоне пропускается.
///
/// Для каждого файла: прогноз сканера и фактический размер по каждому пресету, запасная оценка размера
/// оригинала и замеры для коэффициентов `CompressionTuning`:
/// - доля размера оригинала при `referenceQuality` в исходном разрешении → `photoSizeRatio[формат]`;
/// - наклон ln(размер) от качества 0,5…0,9 → `qualitySizeExponent`;
/// - размер при вдвое меньшей длинной стороне → `photoResolutionExponent`.
@Suite(.enabled(if: Calibration.isEnabled), .serialized)
struct PhotoCalibrationTests {
    static let qualities = [0.5, 0.6, 0.7, 0.8, 0.9]

    @Test("Калибровка фото на Fixtures/")
    func calibrate() async throws {
        let tuning = CompressionTuning.default
        let files = Fixtures.allFiles().filter {
            UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true
        }
        try #require(!files.isEmpty, "В \(Fixtures.directory.path()) нет фото")
        let compressor = PhotoCompressor(outputDirectory: try MediaFixtures.makeDirectory())
        let referenceIndex = try #require(Self.qualities.firstIndex(of: tuning.referenceQuality))

        var presetRows: [[String]] = []
        var sweepRows: [[String]] = []
        var fallbackRows: [[String]] = []
        var predictionErrors: [Double] = []
        var exponents: [Double] = []
        var resolutionExponents: [Double] = []
        var ratios: [PhotoFormat: [Double]] = [:]
        var skipped: [String] = []

        for url in files {
            let name = url.lastPathComponent
            guard let info = PhotoFileInfo(url) else {
                skipped.append(name)
                continue
            }
            let item = MediaItem(
                id: name, kind: .photo, photoFormat: info.format, pixelWidth: info.width, pixelHeight: info.height,
                fileSize: info.fileSize, traits: info.isScreenshot ? .screenshot : [])
            let kind = "\(info.format.rawValue)\(info.isScreenshot ? ", скриншот" : "") \(info.width)×\(info.height)"

            if let fallback = tuning.estimatedOriginalSize(
                kind: .photo, photoFormat: info.format, pixelWidth: info.width, pixelHeight: info.height, duration: 0)
            {
                fallbackRows.append([
                    name, kind, Calibration.bytes(info.fileSize), Calibration.bytes(fallback),
                    Calibration.number(Double(info.fileSize) / Double(info.width * info.height), digits: 3),
                ])
            }

            for preset in CompressionPreset.allCases {
                let settings = CompressionSettings(preset: preset)
                let estimate = SavingsEstimator(settings: settings, tuning: tuning).estimate(for: item)
                let start = ContinuousClock.now
                let outcome = try await compressor.compress(
                    CompressionInput(fileURL: url, settings: settings, traits: item.traits), progress: { _ in })
                let elapsed = ContinuousClock.now - start
                let actual = Self.resultSize(of: outcome)
                if let estimate {
                    predictionErrors.append(Double(actual) / Double(max(estimate.estimatedSize, 1)))
                }
                presetRows.append([
                    name, kind, preset.rawValue, Calibration.bytes(info.fileSize),
                    estimate.map { "≈" + Calibration.bytes($0.estimatedSize) } ?? "—",
                    Calibration.bytes(actual) + (outcome.isAlreadyOptimal ? " (оптимален)" : ""),
                    estimate.map { Calibration.number(Double(actual) / Double(max($0.estimatedSize, 1))) } ?? "—",
                    elapsed.formatted(.units(allowed: [.seconds, .milliseconds], width: .narrow)),
                ])
            }

            // Качество → размер в исходном разрешении, без правила скриншотов.
            var sizes: [Double] = []
            for quality in Self.qualities {
                sizes.append(
                    Double(try await size(of: url, quality: quality, maxLongSide: nil, compressor: compressor)))
            }
            let fit = Calibration.linearFit(x: Self.qualities, y: sizes.map { log($0) })
            if let fit {
                exponents.append(fit.slope)
            }
            let ratio = sizes[referenceIndex] / Double(info.fileSize)
            ratios[info.format, default: []].append(ratio)

            // Разрешение: длинная сторона вдвое меньше при том же качестве.
            let longSide = max(info.width, info.height)
            let halfSize = Double(
                try await size(
                    of: url, quality: tuning.referenceQuality, maxLongSide: longSide / 2, compressor: compressor))
            let resolutionExponent = log(halfSize / sizes[referenceIndex]) / log(0.25)
            resolutionExponents.append(resolutionExponent)

            sweepRows.append(
                [name, kind]
                    + sizes.map { Calibration.number($0 / Double(info.fileSize), digits: 2) }
                    + [
                        fit.map { Calibration.number($0.slope) } ?? "—",
                        Calibration.number(resolutionExponent),
                    ])
        }

        var suggestions: [[String]] = [
            [
                "qualitySizeExponent", Calibration.number(tuning.qualitySizeExponent),
                Calibration.median(exponents).map { Calibration.number($0) } ?? "—", "\(exponents.count)",
            ],
            [
                "photoResolutionExponent", Calibration.number(tuning.photoResolutionExponent),
                Calibration.median(resolutionExponents).map { Calibration.number($0) } ?? "—",
                "\(resolutionExponents.count)",
            ],
        ]
        for format in PhotoFormat.allCases {
            guard let values = ratios[format] else { continue }
            suggestions.append([
                "photoSizeRatio[.\(format.rawValue)]",
                tuning.photoSizeRatio[format].map { Calibration.number($0) } ?? "—",
                Calibration.median(values).map { Calibration.number($0) } ?? "—", "\(values.count)",
            ])
        }

        var report = """
            # Калибровка фото

            Файлов: \(files.count - skipped.count)\(skipped.isEmpty ? "" : ", пропущено: \(skipped.joined(separator: ", "))").
            Модель: размер оригинала × photoSizeRatio[формат] × e^(qualitySizeExponent · (качество − \
            \(tuning.referenceQuality))) × (пиксели результата / пиксели оригинала)^photoResolutionExponent.
            Факт / прогноз по всем пресетам: медиана \
            \(Calibration.median(predictionErrors).map { Calibration.number($0) } ?? "—"), \
            разброс \(Calibration.number(predictionErrors.min() ?? 0))…\(Calibration.number(predictionErrors.max() ?? 0)).

            ## Предлагаемые значения `CompressionTuning`

            """
        report += Calibration.table(["Коэффициент", "Сейчас", "Медиана по набору", "Файлов"], suggestions)
        report += "\n\n## Пресеты: прогноз сканера и факт\n\n"
        report += Calibration.table(
            ["Файл", "Тип", "Пресет", "Оригинал", "Прогноз", "Факт", "Факт / прогноз", "Время"], presetRows)
        report += "\n\n## Размер HEIC / размер оригинала по качеству (исходное разрешение)\n\n"
        report += Calibration.table(
            ["Файл", "Тип"] + Self.qualities.map { Calibration.number($0, digits: 1) }
                + ["Наклон ln(размер)", "Показатель разрешения"], sweepRows)
        report += "\n\n## Запасная оценка размера оригинала (без KVC `fileSize`)\n\n"
        report += Calibration.table(["Файл", "Тип", "Размер", "Оценка", "Байт на пиксель"], fallbackRows)
        report += "\n"
        try Calibration.write(report, named: "calibration-photo.md")
    }

    /// Размер результата при заданном качестве и длинной стороне, без правила скриншотов.
    private func size(of url: URL, quality: Double, maxLongSide: Int?, compressor: PhotoCompressor) async throws
        -> Int64
    {
        var settings = CompressionSettings()
        settings.photo = PhotoSettings(quality: quality, maxLongSide: maxLongSide)
        let outcome = try await compressor.compress(
            CompressionInput(fileURL: url, settings: settings), progress: { _ in })
        return Self.resultSize(of: outcome)
    }

    static func resultSize(of outcome: CompressionOutcome) -> Int64 {
        switch outcome {
        case .compressed(let file):
            CompressionWorkspace.removeItem(at: file.url)
            return file.resultSize
        case .alreadyOptimal(_, let resultSize):
            return resultSize
        }
    }
}

extension CompressionOutcome {
    var isAlreadyOptimal: Bool {
        if case .alreadyOptimal = self { return true }
        return false
    }
}

/// Что сканер знает о фото: формат, размер кадра (с учётом ориентации), размер файла, скриншот ли это.
struct PhotoFileInfo {
    var format: PhotoFormat
    var width: Int
    var height: Int
    var fileSize: Int64
    var isScreenshot: Bool

    init?(_ url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let type = CGImageSourceGetType(source),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            let fileSize = try? CompressionWorkspace.fileSize(of: url)
        else { return nil }
        format = PhotoFormat(uniformTypeIdentifier: type as String)
        // Ориентации 5…8 — поворот на 90°: PHAsset отдаёт размеры уже повёрнутого кадра.
        let rotated = ((properties[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        self.width = rotated ? height : width
        self.height = rotated ? width : height
        self.fileSize = fileSize
        // Скриншоты iOS помечены в EXIF UserComment; запасной признак — имя файла.
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let comment = exif?[kCGImagePropertyExifUserComment] as? String
        isScreenshot =
            comment == "Screenshot" || url.lastPathComponent.localizedCaseInsensitiveContains("screenshot")
            || url.lastPathComponent.localizedCaseInsensitiveContains("скриншот")
    }
}
