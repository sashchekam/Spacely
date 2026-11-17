import Photos
import PhotosUI
import SpacelyCore
import UIKit

extension PhotoLibraryClient {
    /// Живая реализация на PhotoKit (уровень доступа `.readWrite`: приложение и читает, и сохраняет файлы).
    public static func live() -> Self {
        Self(
            authorizationStatus: {
                LibraryAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite))
            },
            requestAuthorization: {
                LibraryAccess(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
            },
            presentLimitedLibraryPicker: {
                await presentLimitedLibraryPicker()
            }
        )
    }

    @MainActor
    private static func presentLimitedLibraryPicker() async {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        guard var controller = window?.rootViewController else { return }
        // Поверх открытых шторок.
        while let presented = controller.presentedViewController, !presented.isBeingDismissed {
            controller = presented
        }
        _ = await PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller)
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
