import SpacelyCore

extension CompressionQueueClient {
    /// Клиент поверх очереди. Очередь создаётся в `App` (`AppDependencies`) — одна на процесс.
    public static func live(queue: CompressionQueue) -> Self {
        Self(
            updates: { queue.updates() },
            enqueue: { items, settings, saveMode in
                try await queue.enqueue(items, settings: settings, saveMode: saveMode)
            },
            resume: { await queue.resume() },
            cancel: { await queue.cancel() },
            retryFailed: { await queue.retryFailed() },
            deleteOriginals: { try await queue.deleteOriginals() },
            close: { await queue.close() }
        )
    }
}
