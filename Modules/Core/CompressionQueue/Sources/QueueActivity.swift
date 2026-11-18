import Foundation

/// Queue ↔ system: background execution, idle timer, returning to the app.
///
/// Methods are called from the queue actor and don't wait: the implementation hops to the main thread itself,
/// preserving call order.
public protocol QueueActivity: Sendable {
    /// - Parameter onExpiration: the system takes the time back (background time is over or the user stopped the task
    ///   in the system indicator); the queue pauses itself and calls `end()`.
    func begin(onExpiration: @escaping @Sendable () -> Void)
    /// Progress for the system indicator (iOS 26).
    func update(completed: Int, total: Int, fraction: Double)
    func end()
    func foregroundEvents() -> AsyncStream<Void>
}
