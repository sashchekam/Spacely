import Foundation

public struct ThermalMonitor: Sendable {
    public var isOverheated: @Sendable () -> Bool
    /// Without duplicates. The stream lives while it's being read.
    public var changes: @Sendable () -> AsyncStream<Bool>

    public init(
        isOverheated: @escaping @Sendable () -> Bool,
        changes: @escaping @Sendable () -> AsyncStream<Bool>
    ) {
        self.isOverheated = isOverheated
        self.changes = changes
    }

    public static let live = ThermalMonitor(
        isOverheated: { ProcessInfo.processInfo.thermalState.isOverheated },
        changes: {
            AsyncStream { continuation in
                let last = LastValue(ProcessInfo.processInfo.thermalState.isOverheated)
                let observer = NotificationCenter.default.addObserver(
                    forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil
                ) { _ in
                    let overheated = ProcessInfo.processInfo.thermalState.isOverheated
                    if last.replace(with: overheated) != overheated {
                        continuation.yield(overheated)
                    }
                }
                let token = UncheckedSendable(observer)
                continuation.onTermination = { _ in
                    NotificationCenter.default.removeObserver(token.value)
                }
            }
        }
    )

    public static let normal = ThermalMonitor(isOverheated: { false }, changes: { AsyncStream { $0.finish() } })
}

extension ProcessInfo.ThermalState {
    /// The system is already throttling performance, so compression waits.
    public var isOverheated: Bool {
        switch self {
        case .serious, .critical: true
        case .nominal, .fair: false
        @unknown default: true
        }
    }
}

private final class LastValue: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool

    init(_ value: Bool) {
        self.value = value
    }

    func replace(with newValue: Bool) -> Bool {
        lock.withLock {
            defer { value = newValue }
            return value
        }
    }
}

/// The `NotificationCenter` observer token (not `Sendable`) for `onTermination`.
struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
