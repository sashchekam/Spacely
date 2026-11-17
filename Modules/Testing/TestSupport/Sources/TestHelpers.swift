import Foundation

/// Ошибка с сообщением — когда тесту нужно прервать проверку с понятной причиной.
public struct TestFailure: Error, CustomStringConvertible {
    public var description: String

    public init(_ description: String) {
        self.description = description
    }
}

/// Потокобезопасный список значений: собирает то, что колбэки присылают с чужих потоков (прогресс).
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
