import Foundation

/// Перегрев устройства: при `thermalState` `.serious` / `.critical` очередь ставится на паузу.
public struct ThermalMonitor: Sendable {
    /// Перегрето ли устройство сейчас.
    public var isOverheated: @Sendable () -> Bool
    /// Изменения признака перегрева (без повторов). Поток живёт, пока его читают.
    public var changes: @Sendable () -> AsyncStream<Bool>

    public init(
        isOverheated: @escaping @Sendable () -> Bool,
        changes: @escaping @Sendable () -> AsyncStream<Bool>
    ) {
        self.isOverheated = isOverheated
        self.changes = changes
    }

    /// `ProcessInfo.thermalState` и `thermalStateDidChangeNotification`.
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

    /// Никогда не перегревается — для тестов и превью.
    public static let normal = ThermalMonitor(isOverheated: { false }, changes: { AsyncStream { $0.finish() } })
}

extension ProcessInfo.ThermalState {
    /// `.serious` и `.critical`: система уже снижает производительность — сжатие подождёт.
    public var isOverheated: Bool {
        switch self {
        case .serious, .critical: true
        case .nominal, .fair: false
        @unknown default: true
        }
    }
}

/// Последнее значение под замком — чтобы не присылать одно и то же дважды.
private final class LastValue: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool

    init(_ value: Bool) {
        self.value = value
    }

    /// Записать новое значение и вернуть прежнее.
    func replace(with newValue: Bool) -> Bool {
        lock.withLock {
            defer { value = newValue }
            return value
        }
    }
}

/// Токен наблюдателя `NotificationCenter` (не `Sendable`) для `onTermination`.
struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
