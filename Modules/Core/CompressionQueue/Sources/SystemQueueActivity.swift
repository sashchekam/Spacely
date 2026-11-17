import BackgroundTasks
import UIKit
import os

/// Живая реализация `QueueActivity`.
///
/// - iOS 26+: `BGContinuedProcessingTask` — сжатие продолжается после сворачивания, система показывает
///   индикатор «Готово N из M». Если система не может запустить задачу сразу, — как на iOS 17–25.
/// - iOS 17–25: `beginBackgroundTask` — после сворачивания ~30 с на досжатие, затем очередь на паузе
///   до возврата в приложение.
/// - Пока очередь работает, экран не гаснет (`isIdleTimerDisabled`).
@MainActor
public final class SystemQueueActivity: QueueActivity {
    /// Префикс идентификатора задачи: `<bundle id>.compression` — в Info.plist разрешено `<bundle id>.compression.*`.
    private let identifierPrefix: String
    private let logger = Logger(subsystem: "Spacely", category: "CompressionQueue")

    private var isActive = false
    private var onExpiration: (@Sendable () -> Void)?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// Идентификатор отправленного запроса `BGContinuedProcessingTaskRequest`.
    private var continuedTaskID: String?
    /// Запущенная `BGContinuedProcessingTask` (iOS 26).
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

    // MARK: - Главный поток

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

    /// Система забирает время: очередь встаёт на паузу, задача завершается сразу — иначе iOS завершит процесс.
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
            // Вызывается на главном потоке.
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
        // Обработчики `BGContinuedProcessingTask` разрешено регистрировать после запуска; один идентификатор —
        // один обработчик, поэтому у каждого запуска очереди свой.
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            MainActor.assumeIsolated { self.continuedTaskLaunched(task, id: id) }
        }
        guard registered else {
            logger.error("Не удалось зарегистрировать фоновую задачу \(id, privacy: .public)")
            return false
        }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
        // Запустить сразу или не запускать: иначе задача встанет в системную очередь, а сжатие уже идёт.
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
