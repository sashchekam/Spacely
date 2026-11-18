import Foundation

/// Real test media from `Fixtures/` at the repository root (not in git), for calibration.
///
/// Simulator processes can't read `~/Desktop` (TCC), so `scripts/sim.sh calibrate` copies the directory to
/// `~/Library/Developer/Xcode/DerivedData/Spacely-CLI/Fixtures` and passes the path in `SPACELY_FIXTURES`. Without the
/// variable the repository directory is used.
public enum Fixtures {
    public static var directory: URL {
        if let path = ProcessInfo.processInfo.environment["SPACELY_FIXTURES"], !path.isEmpty {
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        return URL(filePath: #filePath)
            .deletingLastPathComponent()  // Sources
            .deletingLastPathComponent()  // TestSupport
            .deletingLastPathComponent()  // Testing
            .deletingLastPathComponent()  // Modules
            .deletingLastPathComponent()  // repository root
            .appending(path: "Fixtures", directoryHint: .isDirectory)
    }

    /// `nil` if missing (the test should be skipped).
    public static func url(named name: String) -> URL? {
        let url = directory.appending(path: name)
        return FileManager.default.fileExists(atPath: url.path()) ? url : nil
    }

    /// Recursive, without hidden files.
    public static func allFiles() -> [URL] {
        guard
            let enumerator = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        else { return [] }
        return enumerator.compactMap { $0 as? URL }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.path() < $1.path() }
    }
}
