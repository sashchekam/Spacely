import Foundation

/// Реальные тестовые медиа из папки `Fixtures/` в корне репозитория (вне git) — для калибровки.
///
/// Процессы симулятора не читают `~/Desktop` (TCC), поэтому `scripts/sim.sh calibrate` копирует папку
/// в `~/Library/Developer/Xcode/DerivedData/Spacely-CLI/Fixtures` и передаёт путь в `SPACELY_FIXTURES`.
/// Без переменной используется папка в репозитории (работает, если репозиторий не в защищённой папке).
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
            .deletingLastPathComponent()  // корень репозитория
            .appending(path: "Fixtures", directoryHint: .isDirectory)
    }

    /// URL файла фикстуры или `nil`, если его нет (тест стоит пропустить).
    public static func url(named name: String) -> URL? {
        let url = directory.appending(path: name)
        return FileManager.default.fileExists(atPath: url.path()) ? url : nil
    }

    /// Все файлы папки (рекурсивно), кроме скрытых; пусто — фикстур нет.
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
