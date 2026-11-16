import Foundation

/// Где сканер хранит токен изменений галереи между запусками.
///
/// Токен сохраняется только после того, как изменения записаны в кэш: если приложение выгрузят раньше,
/// следующий запуск применит те же изменения ещё раз (это безопасно). Пустой кэш при наличии токена
/// сканер не считает актуальным и сканирует галерею с нуля.
public struct ChangeTokenStorage: Sendable {
    public var load: @Sendable () -> Data?
    public var save: @Sendable (Data?) -> Void

    public init(load: @escaping @Sendable () -> Data?, save: @escaping @Sendable (Data?) -> Void) {
        self.load = load
        self.save = save
    }

    /// `UserDefaults.standard` (причина CA92.1 в Privacy Manifest уже объявлена).
    public static func userDefaults(key: String = "LibraryScanner.changeToken") -> Self {
        Self(
            load: { UserDefaults.standard.data(forKey: key) },
            save: { UserDefaults.standard.set($0, forKey: key) }
        )
    }
}
