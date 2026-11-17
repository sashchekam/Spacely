import Dependencies
import DependenciesMacros
import Foundation

/// Доступ к галерее. Живая реализация — `PhotoLibraryClient.live()` в модуле `PhotoLibrary`.
@DependencyClient
public struct PhotoLibraryClient: Sendable {
    /// Текущий статус без запроса у пользователя.
    public var authorizationStatus: @Sendable () -> LibraryAccess = { .notDetermined }
    /// Системный запрос доступа; если пользователя уже спрашивали, сразу возвращает текущий статус.
    public var requestAuthorization: @Sendable () async -> LibraryAccess = { .notDetermined }
    /// Ограниченный доступ: системный экран выбора файлов, которые видит приложение.
    /// Сканер узнаёт об изменении выбора сам (`PHPhotoLibraryChangeObserver`).
    public var presentLimitedLibraryPicker: @Sendable () async -> Void
}

extension PhotoLibraryClient: TestDependencyKey {
    public static let testValue = PhotoLibraryClient()

    public static let previewValue = PhotoLibraryClient(
        authorizationStatus: { .full },
        requestAuthorization: { .full },
        presentLimitedLibraryPicker: { }
    )
}

extension DependencyValues {
    public var photoLibrary: PhotoLibraryClient {
        get { self[PhotoLibraryClient.self] }
        set { self[PhotoLibraryClient.self] = newValue }
    }
}
