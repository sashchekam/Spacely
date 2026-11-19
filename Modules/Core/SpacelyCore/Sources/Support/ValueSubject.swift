import Dependencies
import Foundation

/// The current value and the streams of its changes: remote config, the analytics status.
public final class ValueSubject<Value: Equatable & Sendable>: Sendable {
    private struct State {
        var value: Value
        var subscribers: [UUID: AsyncStream<Value>.Continuation] = [:]
    }

    private let state: LockIsolated<State>

    public init(_ value: Value) {
        state = LockIsolated(State(value: value))
    }

    public var value: Value { state.value.value }

    /// Subscribers get only actual changes, in order: they're sent under the lock. Returns what `change` returns, read
    /// under the same lock.
    @discardableResult
    public func update<Result: Sendable>(_ change: @Sendable (inout Value) -> Result) -> Result {
        state.withValue { state in
            var value = state.value
            let result = change(&value)
            if value != state.value {
                state.value = value
                for continuation in state.subscribers.values {
                    continuation.yield(value)
                }
            }
            return result
        }
    }

    /// The current value first, then every change; a slow subscriber gets only the latest.
    public func updates() -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(of: Value.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuation.onTermination = { [state] _ in
            state.withValue { _ = $0.subscribers.removeValue(forKey: id) }
        }
        state.withValue { state in
            state.subscribers[id] = continuation
            continuation.yield(state.value)
        }
        return stream
    }
}
