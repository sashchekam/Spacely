import ComposableArchitecture
import Foundation
import SpacelyCore

/// Прогресс и результат сжатия, удаление оригиналов, инструкция про «Недавно удалённые».
///
/// В режиме «Заменить» оригиналы удаляются одним системным подтверждением, как только пачка обработана;
/// в режиме «Копия» — по кнопке «Удалить оригиналы».
@Reducer
public struct CompressionRunFeature {
    @ObservableState
    public struct State: Equatable, Sendable {
        /// Состояние очереди; `nil` — ещё не получено.
        public var queue: CompressionQueueState?
        public var deletion: Deletion = .notRequested
        /// С какого момента и доли считается скорость — для «Осталось ≈ 4 мин».
        public var progressStart: ProgressStart?
        /// Сколько осталось; `nil` — пока не оценить.
        public var remaining: Duration?
        /// Открыта инструкция «Как очистить „Недавно удалённые“».
        public var showsCleanupSteps = false
        /// «Остановить сжатие?» на экране.
        public var isCancelConfirmationPresented = false

        public init(queue: CompressionQueueState? = nil) {
            self.queue = queue
        }

        public var batch: CompressionBatch? { queue?.batch }

        public var isFinished: Bool { queue?.status == .finished }

        /// Сколько места уже освобождено или освободится после удаления оригиналов.
        public var savedBytes: Int64 { batch?.savedBytes ?? 0 }

        /// Можно предложить «Удалить оригиналы».
        public var canDeleteOriginals: Bool {
            isFinished && !(batch?.completedJobs.isEmpty ?? true) && deletion != .deleted && deletion != .inProgress
        }
    }

    public struct ProgressStart: Equatable, Sendable {
        public var date: Date
        public var fraction: Double

        public init(date: Date, fraction: Double) {
            self.date = date
            self.fraction = fraction
        }
    }

    /// Оценка оставшегося времени: не раньше чем через 5 с и 2% прогресса после старта или паузы.
    static func remaining(from start: ProgressStart, now: Date, fraction: Double) -> Duration? {
        let elapsed = now.timeIntervalSince(start.date)
        let done = fraction - start.fraction
        guard elapsed >= 5, done >= 0.02 else { return nil }
        return .seconds(elapsed * (1 - fraction) / done)
    }

    public enum Deletion: Equatable, Sendable {
        case notRequested
        case inProgress
        case deleted
        /// Пользователь отказался в системном диалоге — остаётся кнопка «Удалить оригиналы».
        case declined
        case failed(String)
    }

    public enum Action: BindableAction, Sendable {
        case binding(BindingAction<State>)
        /// Экран появился: подписаться на очередь.
        case task
        case queueUpdated(CompressionQueueState)
        case resumeButtonTapped
        /// «Остановить» — спросить подтверждение.
        case cancelButtonTapped
        case cancelConfirmed
        case retryButtonTapped
        case cleanupStepsButtonTapped
        case openPhotosButtonTapped
        case deleteOriginalsButtonTapped
        case deletionFinished(Deletion)
        case doneButtonTapped
    }

    @Dependency(\.compressionQueue)
    var compressionQueue
    @Dependency(\.dismiss)
    var dismiss
    @Dependency(\.date.now)
    var now
    @Dependency(\.openURL)
    var openURL

    /// Открывает приложение «Фото».
    static let photosURL = URL(string: "photos-redirect://")!

    public init() { }

    private enum CancelID {
        case updates
    }

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .binding:
                return .none

            case .task:
                return .run { [compressionQueue] send in
                    for await queue in compressionQueue.updates() {
                        await send(.queueUpdated(queue))
                    }
                }
                .cancellable(id: CancelID.updates, cancelInFlight: true)

            case .queueUpdated(let queue):
                let wasFinished = state.isFinished
                let wasRunning = state.queue?.status == .running
                state.queue = queue
                if queue.status == .running {
                    if !wasRunning || state.progressStart == nil {
                        state.progressStart = ProgressStart(date: now, fraction: queue.fractionCompleted)
                    }
                    state.remaining = state.progressStart.flatMap {
                        Self.remaining(from: $0, now: now, fraction: queue.fractionCompleted)
                    }
                } else {
                    state.progressStart = nil
                    state.remaining = nil
                }
                guard queue.status == .finished else {
                    // После «Повторить» появятся новые сжатые файлы — и новые оригиналы на удаление.
                    if state.deletion != .inProgress {
                        state.deletion = .notRequested
                    }
                    return .none
                }
                // «Заменить»: одно системное подтверждение на всю пачку, как только она обработана.
                guard !wasFinished, queue.batch?.saveMode == .replace, state.deletion == .notRequested,
                    state.canDeleteOriginals
                else { return .none }
                return .send(.deleteOriginalsButtonTapped)

            case .resumeButtonTapped:
                return .run { [compressionQueue] _ in await compressionQueue.resume() }

            case .cancelButtonTapped:
                state.isCancelConfirmationPresented = true
                return .none

            case .cancelConfirmed:
                state.isCancelConfirmationPresented = false
                return .run { [compressionQueue] _ in await compressionQueue.cancel() }

            case .cleanupStepsButtonTapped:
                state.showsCleanupSteps.toggle()
                return .none

            case .openPhotosButtonTapped:
                return .run { [openURL] _ in await openURL(Self.photosURL) }

            case .retryButtonTapped:
                return .run { [compressionQueue] _ in await compressionQueue.retryFailed() }

            case .deleteOriginalsButtonTapped:
                guard state.canDeleteOriginals else { return .none }
                state.deletion = .inProgress
                return .run { [compressionQueue] send in
                    do {
                        try await compressionQueue.deleteOriginals()
                        await send(.deletionFinished(.deleted))
                    } catch LibraryError.deletionDeclined {
                        await send(.deletionFinished(.declined))
                    } catch {
                        await send(.deletionFinished(.failed(CompressionJob.failureMessage(for: error))))
                    }
                }

            case .deletionFinished(let deletion):
                state.deletion = deletion
                return .none

            case .doneButtonTapped:
                // Незавершённая пачка продолжает сжиматься: на обзоре её видно в строке «Сжатие».
                let closes = state.isFinished
                return .concatenate(
                    .cancel(id: CancelID.updates),
                    .run { [compressionQueue, dismiss] _ in
                        if closes {
                            await compressionQueue.close()
                        }
                        await dismiss()
                    }
                )
            }
        }
    }
}
