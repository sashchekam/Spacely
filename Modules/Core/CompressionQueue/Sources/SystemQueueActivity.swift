import BackgroundTasks
import UIKit
import os

/// - iOS 26+: `BGContinuedProcessingTask` keeps compressing in the background with a system progress indicator.
///   If the system can't start the task right away, falls back to the iOS 17–25 behavior.
/// - iOS 17–25: `beginBackgroundTask` gives ~30 s to finish after backgrounding, then the queue pauses until
///   the app returns.
/// - The screen stays on while the queue runs (`isIdleTimerDisabled`).
@MainActor
public final class SystemQueueActivity: QueueActivity {
    /// Info.plist allows `<bundle id>.compression.*`.
    private let identifierPrefix: String
    private let logger = Logger(subsystem: "Spacely", category: "CompressionQueue")

    private var isActive = false
    private var onExpiration: (@Sendable () -> Void)?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var continuedTaskID: String?
    private var continuedTask: BGTask?
    private var completed = 0
    private var total = 0
    private var fraction = 0.0

    public init(identifierPrefix: String) {
        self.identifierPrefix = identifierPrefix
    }

    // MARK: - QueueActivity

    public nonisolated func begin(onExpiration: @escaping @Sendable () -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.start(onExpiration: onExpiration) }
        }
    }

    public nonisolated func update(completed: Int, total: Int, fraction: Double) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.apply(completed: completed, total: total, fraction: fraction) }
        }
    }

    public nonisolated func end() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.stop() }
        }
    }

    public nonisolated func foregroundEvents() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let observer = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil
            ) { _ in
                continuation.yield()
            }
            let token = UncheckedSendable(observer)
            continuation.onTermination = { _ in
                NotificationCenter.default.removeObserver(token.value)
            }
        }
    }

    // MARK: - Main thread

    private func start(onExpiration: @escaping @Sendable () -> Void) {
        stop()
        isActive = true
        self.onExpiration = onExpiration
        UIApplication.shared.isIdleTimerDisabled = true
        if #available(iOS 26, *), submitContinuedProcessingTask() {
            return
        }
        beginBackgroundTask()
    }

    private func apply(completed: Int, total: Int, fraction: Double) {
        let titleChanged = completed != self.completed || total != self.total
        self.completed = completed
        self.total = total
        self.fraction = fraction
        if #available(iOS 26, *), let task = continuedTask as? BGContinuedProcessingTask {
            task.progress.completedUnitCount = Int64((fraction * 1000).rounded())
            if titleChanged {
                task.updateTitle(title, subtitle: subtitle)
            }
        }
    }

    private func stop() {
        guard isActive else { return }
        isActive = false
        onExpiration = nil
        UIApplication.shared.isIdleTimerDisabled = false
        if let task = continuedTask {
            task.setTaskCompleted(success: true)
        } else if let id = continuedTaskID {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id)
        }
        continuedTask = nil
        continuedTaskID = nil
        endBackgroundTask()
    }

    /// The task must end right away, otherwise iOS terminates the process.
    private func expire() {
        guard isActive else { return }
        logger.notice("Время в фоне кончилось — очередь на паузе")
        onExpiration?()
        isActive = false
        onExpiration = nil
        UIApplication.shared.isIdleTimerDisabled = false
        continuedTask?.setTaskCompleted(success: false)
        continuedTask = nil
        continuedTaskID = nil
        endBackgroundTask()
    }

    // MARK: - iOS 17–25

    private func beginBackgroundTask() {
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Spacely.compression") {
            // Called on the main thread.
            MainActor.assumeIsolated { self.expire() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: - iOS 26

    @available(iOS 26, *)
    private func submitContinuedProcessingTask() -> Bool {
        let id = "\(identifierPrefix).\(UUID().uuidString)"
        // `BGContinuedProcessingTask` handlers may be registered after launch; one identifier allows one handler, so
        // each queue run gets its own.
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            MainActor.assumeIsolated { self.continuedTaskLaunched(task, id: id) }
        }
        guard registered else {
            logger.error("Не удалось зарегистрировать фоновую задачу \(id, privacy: .public)")
            return false
        }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
        // Start now or not at all: otherwise the task would wait in the system queue while compression is already
        // running.
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            logger.notice(
                "Фоновая задача не запущена, работаем как на iOS 17–25: \(String(describing: error), privacy: .public)")
            return false
        }
        continuedTaskID = id
        return true
    }

    @available(iOS 26, *)
    private func continuedTaskLaunched(_ task: BGTask, id: String) {
        guard isActive, continuedTaskID == id, let task = task as? BGContinuedProcessingTask else {
            task.setTaskCompleted(success: true)
            return
        }
        continuedTask = task
        task.expirationHandler = {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.expire() }
            }
        }
        task.progress.totalUnitCount = 1000
        task.progress.completedUnitCount = Int64((fraction * 1000).rounded())
        task.updateTitle(title, subtitle: subtitle)
    }

    private var title: String {
        String(localized: LocalizedStringResource("Сжатие фото и видео", bundle: .module))
    }

    private var subtitle: String {
        String(localized: LocalizedStringResource("Готово \(completed) из \(total)", bundle: .module))
    }
}
