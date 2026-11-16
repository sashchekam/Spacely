import AVFoundation
import Foundation
import SpacelyCore
import TestSupport
import Testing
import UniformTypeIdentifiers

@testable import VideoCompressor

/// Калибровка прогноза для видео на реальных файлах (`scripts/sim.sh calibrate`); в обычном прогоне пропускается.
///
/// Прогноз сканера (целевой битрейт × длительность по `MediaItem`, без чтения дорожек) сравнивается
/// с фактическим размером по каждому пресету и с H.264; отдельно — насколько кодировщик попадает
/// в целевой битрейт и с какой скоростью идёт сжатие.
@Suite(.enabled(if: Calibration.isEnabled), .serialized)
struct VideoCalibrationTests {
    @Test("Калибровка видео на Fixtures/")
    func calibrate() async throws {
        let tuning = CompressionTuning.default
        let files = Fixtures.allFiles().filter {
            UTType(filenameExtension: $0.pathExtension)?.conforms(to: .audiovisualContent) == true
        }
        try #require(!files.isEmpty, "В \(Fixtures.directory.path()) нет видео")
        let compressor = VideoCompressor(outputDirectory: try MediaFixtures.makeDirectory(), tuning: tuning)

        var variants: [(String, CompressionSettings)] = CompressionPreset.allCases.map {
            ($0.rawValue, CompressionSettings(preset: $0))
        }
        var h264 = CompressionSettings(preset: .balanced)
        h264.video.codec = .h264
        variants.append(("balanced, H.264", h264))

        var rows: [[String]] = []
        var fallbackRows: [[String]] = []
        var ratios: [Double] = []
        var bitrateAccuracy: [Double] = []
        var skipped: [String] = []

        for url in files {
            let name = url.lastPathComponent
            let fileSize = try CompressionWorkspace.fileSize(of: url)
            guard let info = try? await VideoSourceInfo.load(from: AVURLAsset(url: url), fileSize: fileSize) else {
                skipped.append(name)
                continue
            }
            // То, что видит сканер: размер кадра, длительность и размер файла.
            let item = MediaItem(
                id: name, kind: .video, pixelWidth: info.pixelWidth, pixelHeight: info.pixelHeight,
                duration: info.duration, fileSize: fileSize, traits: info.isHDR ? .hdr : [])
            let source = """
                \(info.pixelWidth)×\(info.pixelHeight), \(Calibration.number(info.frameRate ?? 0, digits: 0)) кадр/с, \
                \(Calibration.number(Double(info.videoBitrate ?? 0) / 1e6, digits: 1)) Мбит/с\(info.isHDR ? ", HDR" : ""), \
                \(Calibration.number(info.duration, digits: 1)) с
                """

            if let fallback = tuning.estimatedOriginalSize(
                kind: .video, photoFormat: nil, pixelWidth: info.pixelWidth, pixelHeight: info.pixelHeight,
                duration: info.duration)
            {
                fallbackRows.append([
                    name, source, Calibration.bytes(fileSize), Calibration.bytes(fallback),
                    Calibration.number(Double(fileSize) / Double(fallback)),
                ])
            }

            for (title, settings) in variants {
                let estimate = SavingsEstimator(settings: settings, tuning: tuning).estimate(for: item)
                let target = settings.video.target(for: info.videoSource, tuning: tuning)
                let start = ContinuousClock.now
                let outcome = try await compressor.compress(
                    CompressionInput(fileURL: url, settings: settings), progress: { _ in })
                let elapsed = (ContinuousClock.now - start) / .seconds(1)

                var actualBitrate: Double?
                let actual: Int64
                switch outcome {
                case .compressed(let file):
                    actual = file.resultSize
                    let track = try await AVURLAsset(url: file.url).loadTracks(withMediaType: .video).first
                    if let track {
                        actualBitrate = Double(try await track.load(.estimatedDataRate))
                    }
                    CompressionWorkspace.removeItem(at: file.url)
                case .alreadyOptimal(_, let resultSize):
                    actual = resultSize
                }
                if let estimate {
                    ratios.append(Double(actual) / Double(max(estimate.estimatedSize, 1)))
                }
                if let actualBitrate, let target {
                    bitrateAccuracy.append(actualBitrate / Double(target.videoBitrate))
                }
                rows.append([
                    name, source, title, Calibration.bytes(fileSize),
                    estimate.map { "≈" + Calibration.bytes($0.estimatedSize) } ?? "—",
                    Calibration.bytes(actual) + (outcome.isAlreadyOptimal ? " (оптимален)" : ""),
                    estimate.map { Calibration.number(Double(actual) / Double(max($0.estimatedSize, 1))) } ?? "—",
                    (target.map { Calibration.number(Double($0.videoBitrate) / 1e6, digits: 1) } ?? "—") + " → "
                        + (actualBitrate.map { Calibration.number($0 / 1e6, digits: 1) } ?? "—"),
                    "\(Calibration.number(elapsed, digits: 1)) с (×\(Calibration.number(info.duration / elapsed, digits: 1)))",
                ])
            }
        }

        var report = """
            # Калибровка видео

            Файлов: \(files.count - skipped.count)\(skipped.isEmpty ? "" : ", пропущено: \(skipped.joined(separator: ", "))").
            Прогноз — как у сканера: только размер кадра, длительность и размер файла.

            ## Итог

            """
        report += Calibration.table(
            ["Показатель", "Медиана", "Замеров"],
            [
                [
                    "Факт / прогноз", Calibration.median(ratios).map { Calibration.number($0) } ?? "—",
                    "\(ratios.count)",
                ],
                [
                    "Фактический / целевой битрейт видео",
                    Calibration.median(bitrateAccuracy).map { Calibration.number($0) } ?? "—",
                    "\(bitrateAccuracy.count)",
                ],
            ])
        report += "\n\n## Пресеты: прогноз сканера и факт\n\n"
        report += Calibration.table(
            [
                "Файл", "Исходник", "Настройки", "Оригинал", "Прогноз", "Факт", "Факт / прогноз",
                "Битрейт видео, Мбит/с: цель → факт", "Время (× реального)",
            ], rows)
        report += "\n\n## Запасная оценка размера оригинала (без KVC `fileSize`)\n\n"
        report += Calibration.table(["Файл", "Исходник", "Размер", "Оценка", "Размер / оценка"], fallbackRows)
        report += "\n"
        try Calibration.write(report, named: "calibration-video.md")
    }
}

extension CompressionOutcome {
    var isAlreadyOptimal: Bool {
        if case .alreadyOptimal = self { return true }
        return false
    }
}
