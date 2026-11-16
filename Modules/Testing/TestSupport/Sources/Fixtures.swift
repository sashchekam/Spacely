import Foundation

/// Доступ к тестовым медиа из папки `Fixtures/` в корне репозитория (вне git).
///
/// Тесты в симуляторе читают файлы прямо с диска Mac, поэтому путь строится от исходников.
public enum Fixtures {
    public static let directory: URL = URL(filePath: #filePath)
        .deletingLastPathComponent()  // Sources
        .deletingLastPathComponent()  // TestSupport
        .deletingLastPathComponent()  // Testing
        .deletingLastPathComponent()  // Modules
        .deletingLastPathComponent()  // корень репозитория
        .appending(path: "Fixtures", directoryHint: .isDirectory)

    /// URL файла фикстуры или `nil`, если его нет (тест стоит пропустить).
    public static func url(named name: String) -> URL? {
        let url = directory.appending(path: name)
        return FileManager.default.fileExists(atPath: url.path()) ? url : nil
    }
}
