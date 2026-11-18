import Foundation

/// Calibration on real files from `Fixtures/` via `scripts/sim.sh calibrate`.
///
/// `PhotoCalibrationTests` / `VideoCalibrationTests` are enabled by `SPACELY_CALIBRATION` (the report directory) and
/// skipped in regular runs. The Markdown report compares the scanner's estimate with the actual size for each file and
/// preset and suggests `CompressionTuning` values.
public enum Calibration {
    public static var isEnabled: Bool { outputDirectory != nil }

    public static var outputDirectory: URL? {
        guard let path = ProcessInfo.processInfo.environment["SPACELY_CALIBRATION"], !path.isEmpty else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }

    /// Also prints it to the test log.
    public static func write(_ report: String, named name: String) throws {
        print(report)
        guard let directory = outputDirectory else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try report.write(to: directory.appending(path: name), atomically: true, encoding: .utf8)
    }

    public static func table(_ header: [String], _ rows: [[String]]) -> String {
        var lines = ["| " + header.joined(separator: " | ") + " |"]
        lines.append("|" + header.map { _ in " --- |" }.joined())
        lines += rows.map { "| " + $0.joined(separator: " | ") + " |" }
        return lines.joined(separator: "\n")
    }

    public static func median(_ values: [Double]) -> Double? {
        let sorted = values.filter(\.isFinite).sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// Least squares fit of y = slope · x + intercept.
    public static func linearFit(x: [Double], y: [Double]) -> (slope: Double, intercept: Double)? {
        guard x.count == y.count, x.count >= 2 else { return nil }
        let n = Double(x.count)
        let meanX = x.reduce(0, +) / n
        let meanY = y.reduce(0, +) / n
        let covariance = zip(x, y).map { ($0 - meanX) * ($1 - meanY) }.reduce(0, +)
        let variance = x.map { ($0 - meanX) * ($0 - meanX) }.reduce(0, +)
        guard variance > 0 else { return nil }
        let slope = covariance / variance
        return (slope, meanY - slope * meanX)
    }

    public static func bytes(_ value: Int64) -> String {
        value.formatted(.byteCount(style: .file))
    }

    public static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)))
    }

    public static func number(_ value: Double, digits: Int = 2) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }
}
