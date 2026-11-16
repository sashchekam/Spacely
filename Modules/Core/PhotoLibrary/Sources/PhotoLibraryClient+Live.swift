import Photos
import SpacelyCore

extension PhotoLibraryClient {
    /// Живая реализация на PhotoKit (уровень доступа `.readWrite`: приложение и читает, и сохраняет файлы).
    public static func live() -> Self {
        Self(
            authorizationStatus: {
                LibraryAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite))
            },
            requestAuthorization: {
                LibraryAccess(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
            }
        )
    }
}

extension LibraryAccess {
    init(_ status: PHAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .authorized: self = .full
        case .limited: self = .limited
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .denied
        }
    }
}
