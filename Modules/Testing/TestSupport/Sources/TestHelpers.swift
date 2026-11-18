import Foundation

public struct TestFailure: Error, CustomStringConvertible {
    public var description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// Collects values callbacks send from other threads (progress).
public final class LockedValues: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []

    public init() { }

    public func append(_ value: Double) {
        lock.withLock { values.append(value) }
    }

    public var all: [Double] {
        lock.withLock { values }
    }
}
