import Foundation

extension LocalizedStringResource.BundleDescription {
    /// Бандл ресурсов этого модуля: `LocalizedStringResource("…", bundle: .module)`.
    static var module: Self { .atURL(Bundle.module.bundleURL) }
}
