import Foundation
import os

/// Рассылка сигнала «данные изменились» всем подписчикам.
///
/// Подписка регистрируется сразу при вызове `stream()` (без перехода на актор), поэтому изменение
/// сразу после подписки не теряется. Подписчику важен сам факт изменения: непрочитанные сигналы сливаются в один.
final class ChangeBroadcaster: Sendable {
    private let continuations = OSAllocatedUnfairLock(initialState: [UUID: AsyncStream<Void>.Continuation]())

    func stream() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.continuations.withLock { _ = $0.removeValue(forKey: id) }
        }
        continuations.withLock { $0[id] = continuation }
        return stream
    }

    func send() {
        for continuation in continuations.withLock({ Array($0.values) }) {
            continuation.yield()
        }
    }
}
