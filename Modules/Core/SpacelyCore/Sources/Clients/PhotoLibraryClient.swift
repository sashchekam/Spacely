import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
public struct PhotoLibraryClient: Sendable {
    public var authorizationStatus: @Sendable () -> LibraryAccess = { .notDetermined }
    /// Returns the current status right away if the user has already been asked.
    public var requestAuthorization: @Sendable () async -> LibraryAccess = { .notDetermined }
    /// The scanner notices selection changes itself (`PHPhotoLibraryChangeObserver`).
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
