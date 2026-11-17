import Foundation

/// Состояние очереди сжатия для интерфейса: пачка, чем занята очередь, файлы в работе.
public struct CompressionQueueState: Equatable, Sendable {
    public enum Status: Hashable, Sendable {
        /// Пачки нет.
        case idle
        /// Файлы сжимаются.
        case running
        /// Очередь остановлена; готовые файлы сохранены, текущие начнутся заново.
        case paused(PauseReason)
        /// Все файлы обработаны. Пачка остаётся до `close` — для экрана результата и удаления оригиналов.
        case finished
    }

    public enum PauseReason: Hashable, Sendable {
        /// Прошлый запуск прервался (выгрузка из памяти, перезапуск):
        /// «Сжатие прервано: готово N из M. Продолжить?» Продолжает пользователь.
        case interrupted
        /// Устройство перегрелось (`thermalState` `.serious` / `.critical`). Очередь продолжит сама, когда остынет.
        case overheated
        /// Время в фоне кончилось (iOS 17–25 — ~30 с, iOS 26 — система остановила задачу).
        /// Очередь продолжит сама, когда приложение снова откроют.
        case backgroundTimeExpired
    }

    public var status: Status
    /// Текущая или последняя пачка; `nil` — очередь пуста.
    public var batch: CompressionBatch?
    /// Файлы в работе: что с ними происходит.
    public var activeJobs: [CompressionJob.ID: JobActivity]

    public init(
        status: Status = .idle, batch: CompressionBatch? = nil, activeJobs: [CompressionJob.ID: JobActivity] = [:]
    ) {
        self.status = status
        self.batch = batch
        self.activeJobs = activeJobs
    }

    public static let idle = CompressionQueueState()

    /// Общий прогресс пачки по объёму файлов, 0…1: готовые файлы целиком, файлы в работе — по доле сжатия.
    public var fractionCompleted: Double {
        guard let batch else { return 0 }
        let total = batch.jobs.reduce(0.0) { $0 + Double(max(1, $1.originalSize)) }
        guard total > 0 else { return 1 }
        let done = batch.jobs.reduce(0.0) { sum, job in
            let weight = Double(max(1, job.originalSize))
            if job.status.isFinished { return sum + weight }
            return sum + weight * (activeJobs[job.id]?.fractionOfJob ?? 0)
        }
        return min(1, done / total)
    }
}

/// Что сейчас происходит с файлом в работе.
public enum JobActivity: Hashable, Sendable {
    /// Копия оригинала во временную папку.
    case preparing
    /// Загрузка оригинала из iCloud, 0…1.
    case downloading(Double)
    /// Сжатие, 0…1.
    case compressing(Double)
    /// Запись результата в галерею.
    case saving

    /// Доля файла в общем прогрессе: считается только сжатие — оно занимает почти всё время.
    var fractionOfJob: Double {
        switch self {
        case .preparing, .downloading: 0
        case .compressing(let fraction): min(1, max(0, fraction))
        case .saving: 1
        }
    }
}

extension CompressionBatch {
    /// Сжатые файлы (без «Уже оптимален»).
    public var completedJobs: [CompressionJob] { jobs.filter { $0.status == .completed } }

    /// Файлы с ошибкой — список неудач с «Повторить».
    public var failedJobs: [CompressionJob] { jobs.filter { $0.status == .failed } }

    /// Сколько места освободится после удаления оригиналов сжатых файлов.
    public var savedBytes: Int64 {
        completedJobs.reduce(0) { $0 + max(0, $1.originalSize - ($1.resultSize ?? $1.originalSize)) }
    }
}

/// Почему очередь не приняла пачку.
public enum CompressionQueueError: Error, Hashable, Sendable {
    /// Предыдущая пачка ещё не обработана: её нужно продолжить или отменить.
    case batchInProgress
    /// Среди файлов нет ни одного, который очередь умеет сжимать (`MediaItem.queueRestriction`).
    case nothingToCompress
    /// Файлов больше `CompressionRules.maxBatchSize`.
    case tooManyFiles
}
