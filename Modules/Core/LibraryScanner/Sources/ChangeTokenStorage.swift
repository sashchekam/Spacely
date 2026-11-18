import Foundation

/// The library change token between launches.
///
/// The token is saved only after the changes are written to the cache: if the app is terminated earlier, the next
/// launch applies the same changes again, which is safe. An empty cache with a token isn't trusted and triggers a full
/// scan.
public struct ChangeTokenStorage: Sendable {
    public var load: @Sendable () -> Data?
    public var save: @Sendable (Data?) -> Void

    public init(load: @escaping @Sendable () -> Data?, save: @escaping @Sendable (Data?) -> Void) {
        self.load = load
        self.save = save
    }

    /// Bump when the scanner starts reading more about each file (V2: Live Photo paired video size). The token is
    /// stored under a new key, so the scanner rescans from scratch and overwrites the cache, leaving no records with
    /// missing values.
    public static let cacheFormatVersion = 2

    /// The CA92.1 reason is already declared in the Privacy Manifest.
    public static func userDefaults(
        key: String = "LibraryScanner.changeToken.v\(cacheFormatVersion)"
    ) -> Self {
        Self(
            load: { UserDefaults.standard.data(forKey: key) },
            save: { UserDefaults.standard.set($0, forKey: key) }
        )
    }
}
