import Foundation

extension Error {
    /// Safe to log with `privacy: .public`: the type and case of a Swift error, or the domain and code of an `NSError`
    /// and of its underlying errors. The description and `userInfo` of system errors are left out: they may contain
    /// file paths and names (`IMG_1234.MOV`).
    public var logSummary: String {
        // `CustomNSError`: `CocoaError`, `URLError` and other wrappers of system errors when not boxed in `any Error`.
        guard Self.self is NSError.Type || self is any CustomNSError else {
            let description = String(describing: self)
            let type = String(describing: Self.self)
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
