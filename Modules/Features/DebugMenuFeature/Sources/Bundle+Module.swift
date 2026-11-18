import Foundation

extension LocalizedStringResource.BundleDescription {
    static var module: Self { .atURL(Bundle.module.bundleURL) }
}
