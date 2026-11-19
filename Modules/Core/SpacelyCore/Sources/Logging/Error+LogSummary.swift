import Foundation

extension Error {
    /// Safe to log with `privacy: .public`: the type and case of a Swift error, or the domain and code of an `NSError`
    /// and of its underlying errors. The description and `userInfo` of system errors are left out: they may contain
    /// file paths and names (`IMG_1234.MOV`).
    public var logSummary: String {
        // The dynamic type, not `Self`: an `NSError` from Objective-C (Firebase) comes with `Self == any Error`, and then
        // `type(of: self)` is the protocol too — only `as Any` reaches the value's type.
        let dynamicType = type(of: self as Any)
        // `CustomNSError`: `CocoaError`, `URLError` and other wrappers of system errors when not boxed in `any Error`.
        guard dynamicType is NSError.Type || self is any CustomNSError else {
            let description = String(describing: self)
            let type = String(describing: dynamicType)
            return description.hasPrefix(type) ? description : "\(type).\(description)"
        }
        var error: NSError? = self as NSError
        var parts: [String] = []
        while let current = error {
            parts.append("\(current.domain) \(current.code)")
            error = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return parts.joined(separator: " ← ")
    }
}
