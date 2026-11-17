import ComposableArchitecture
import DesignSystem
import SpacelyCore
import SwiftUI

/// Прогресс (кольцо, оставшееся время, файлы в работе) и результат («Сэкономлено X», неудачи,
/// удаление оригиналов, «Недавно удалённые»). iPhone — полноэкранная шторка, iPad — form sheet.
public struct CompressionRunView: View {
    @Bindable
    var store: StoreOf<CompressionRunFeature>

    public init(store: StoreOf<CompressionRunFeature>) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Group {
                if store.isFinished {
                    ResultContent(store: store)
                } else {
                    ProgressContent(store: store)
                }
            }
            .background(.screenBackground)
            .navigationTitle(store.isFinished ? Text("Результат", bundle: .module) : Text("Сжатие", bundle: .module))
            .navigationBarTitleDisplayMode(.inline)
            .task { await store.send(.task).finish() }
            .toolbar {
                if !store.isFinished {
                    ToolbarItem(placement: .cancellationAction) {
                        // Сжатие продолжается: на обзоре его видно в карточке «Сжатие».
                        Button {
                            store.send(.doneButtonTapped)
                        } label: {
                            Text("Скрыть", bundle: .module)
                        }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("compressionRun.done")
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: store.isFinished) { wasFinished, isFinished in
            !wasFinished && isFinished
        }
    }
}

// MARK: - Прогресс

private struct ProgressContent: View {
    @Bindable
    var store: StoreOf<CompressionRunFeature>
    @Dependency(\.thumbnails)
    private var thumbnails

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if let queue = store.queue, let batch = queue.batch {
                    ring(queue, batch: batch)
                    pauseNote(queue.status)
                    activeJobs(queue, batch: batch)
                    if batch.savedBytes > 0 {
                        savedCard(batch.savedBytes)
                    }
                } else if store.queue != nil {
                    ContentUnavailableView {
                        Label {
                            Text("Сейчас ничего не сжимается", bundle: .module)
                                .accessibilityIdentifier("compressionRun.status")
                        } icon: {
                            Image(systemName: "checkmark.circle")
                        }
                    }
                } else {
                    ProgressView()
                        .padding(.top, 80)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let batch = store.batch, !batch.isFinished {
                bottom
            }
        }
        .confirmationDialog(
            Text("Остановить сжатие?", bundle: .module),
            isPresented: $store.isCancelConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                store.send(.cancelConfirmed)
            } label: {
                Text("Остановить", bundle: .module)
            }
            .accessibilityIdentifier("compressionRun.cancel.confirm")
        } message: {
            Text("Уже сжатые файлы останутся в галерее.", bundle: .module)
        }
    }

    private func ring(_ queue: CompressionQueueState, batch: CompressionBatch) -> some View {
        let done = batch.finishedCount
        let total = batch.jobs.count
        return VStack(spacing: 14) {
            ProgressRing(progress: queue.fractionCompleted) {
                VStack(spacing: 2) {
                    Text("\(done) из \(total)", bundle: .module)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(done)))
                        .animation(.snappy, value: done)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("готово", bundle: .module)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits([.isStaticText, .updatesFrequently])
            .accessibilityLabel(statusLabel(queue.status, done: done, total: total))
            .accessibilityValue(Text(queue.fractionCompleted.formatted(.percent.precision(.fractionLength(0)))))
            .accessibilityIdentifier("compressionRun.status")

            if let remaining = store.remaining {
                Group {
                    if remaining < .seconds(60) {
                        Text("Осталось меньше минуты", bundle: .module)
                    } else {
                        Text("Осталось ≈ \(Self.format(remaining))", bundle: .module)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityIdentifier("compressionRun.remaining")
            }
        }
    }

    static func format(_ remaining: Duration) -> String {
        // Округляем вверх до минуты: «≈ 2 мин», а не «≈ 1 мин» при 1 мин 40 с.
        let minutes = (remaining.components.seconds + 59) / 60
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private func statusLabel(_ status: CompressionQueueState.Status, done: Int, total: Int) -> Text {
        switch status {
        case .paused(.interrupted):
            Text("Сжатие прервано: готово \(done) из \(total)", bundle: .module)
        case .paused:
            Text("Пауза: готово \(done) из \(total)", bundle: .module)
        case .idle, .running, .finished:
            Text("Сжатие: готово \(done) из \(total)", bundle: .module)
        }
    }

    @ViewBuilder
    private func pauseNote(_ status: CompressionQueueState.Status) -> some View {
        switch status {
        case .paused(.interrupted):
            InfoBanner(
                systemImage: "exclamationmark.arrow.circlepath",
                message: Text("Сжатие прервалось. Готовые файлы сохранены, остальные сожмутся заново.", bundle: .module)
            ) {
                Button {
                    store.send(.resumeButtonTapped)
                } label: {
                    Text("Продолжить", bundle: .module)
                }
                .accessibilityIdentifier("compressionRun.resume")
            }
        case .paused(.overheated):
            InfoBanner(
                systemImage: "thermometer.high",
                message: Text("Устройство перегрелось. Сжатие продолжится, когда оно остынет.", bundle: .module))
        case .paused(.backgroundTimeExpired):
            InfoBanner(
                systemImage: "pause.circle",
                message: Text("Приложение было свёрнуто. Сжатие продолжится само.", bundle: .module))
        case .idle, .running, .finished:
            EmptyView()
        }
    }

    @ViewBuilder
    private func activeJobs(_ queue: CompressionQueueState, batch: CompressionBatch) -> some View {
        let jobs = batch.jobs.filter { queue.activeJobs[$0.id] != nil }
        if !jobs.isEmpty {
            VStack(spacing: 12) {
                ForEach(jobs.prefix(4)) { job in
                    if let activity = queue.activeJobs[job.id] {
                        jobCard(job, activity: activity)
                    }
                }
            }
        }
    }

    private func jobCard(_ job: CompressionJob, activity: JobActivity) -> some View {
        HStack(spacing: 12) {
            MediaThumbnail(id: job.assetID) { [thumbnails] in
                await thumbnails.image(job.assetID, CGSize(width: 180, height: 180))
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(
                        "\(MediaPhrases.kindTitle(job.kind)) · \(job.originalSize.formatted(.byteCount(style: .file)))",
                        bundle: .module
                    )
                    .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    if let fraction = activity.fraction {
                        Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                activityTitle(activity)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let fraction = activity.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView(value: 0)
                        .opacity(0.4)
                }
            }
        }
        .card(padding: 12, cornerRadius: 16)
        .accessibilityElement(children: .combine)
    }

    private func activityTitle(_ activity: JobActivity) -> Text {
        switch activity {
        case .preparing: Text("Подготовка", bundle: .module)
        case .downloading: Text("Загрузка из iCloud", bundle: .module)
        case .compressing: Text("Сжатие", bundle: .module)
        case .saving: Text("Сохранение в «Фото»", bundle: .module)
        }
    }

    private func savedCard(_ bytes: Int64) -> some View {
        HStack {
            Text("Сжатые файлы легче на", bundle: .module)
                .font(.subheadline)
            Spacer(minLength: 8)
            Text("≈ \(bytes.formatted(.byteCount(style: .file)))", bundle: .module)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(.tint)
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(bytes)))
                .animation(.snappy, value: bytes)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var bottom: some View {
        VStack(spacing: 14) {
            if store.queue?.status == .running, #unavailable(iOS 26) {
                Label {
                    Text("Не закрывайте приложение до завершения сжатия", bundle: .module)
                } icon: {
                    Image(systemName: "info.circle")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }
            Button(role: .destructive) {
                store.send(.cancelButtonTapped)
            } label: {
                Text("Остановить", bundle: .module)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("compressionRun.cancel")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.screenBackground)
    }
}

extension JobActivity {
    /// Доля выполнения шага для процентов; `nil` — шаг без измеримого прогресса.
    fileprivate var fraction: Double? {
        switch self {
        case .downloading(let fraction), .compressing(let fraction): min(1, max(0, fraction))
        case .preparing, .saving: nil
        }
    }
}

// MARK: - Результат

private struct ResultContent: View {
    let store: StoreOf<CompressionRunFeature>
    @Dependency(\.thumbnails)
    private var thumbnails
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @State
    private var appeared = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let batch = store.batch {
                    header(batch)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 20)
                    if !batch.failedJobs.isEmpty {
                        failures(batch.failedJobs)
                    }
                    deletion(batch)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                store.send(.doneButtonTapped)
            } label: {
                Text("Готово", bundle: .module)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("compressionRun.done")
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.screenBackground)
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeIn(duration: 0.2) : .spring(duration: 0.5, bounce: 0.4)) {
                appeared = true
            }
        }
    }

    private func header(_ batch: CompressionBatch) -> some View {
        let completed = batch.completedJobs
        return VStack(spacing: 4) {
            Image(systemName: completed.isEmpty ? "exclamationmark" : "checkmark")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.tint)
                .frame(width: 72, height: 72)
                .background(.accentSoft, in: Circle())
                .scaleEffect(appeared || reduceMotion ? 1 : 0.4)
                .opacity(appeared ? 1 : 0)
                .padding(.bottom, 14)
                .accessibilityHidden(true)
            Text("Сэкономлено", bundle: .module)
                .font(.headline.weight(.regular))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            SavingsAmount(appeared ? batch.savedBytes : 0, style: .result)
                .accessibilityLabel(
                    Text(
                        "Сжато файлов: \(completed.count) из \(batch.jobs.count), экономия ≈ \(batch.savedBytes.formatted(.byteCount(style: .file)))",
                        bundle: .module)
                )
                .accessibilityIdentifier("compressionRun.status")
            Text(subtitle(batch))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
        }
    }

    /// «11 видео сжато · оригиналы удалены».
    private func subtitle(_ batch: CompressionBatch) -> String {
        let completed = batch.completedJobs
        var parts: [String] = []
        let kind = MediaPhrases.commonKind(of: completed.map(\.kind))
        parts.append(String(localized: "Сжато: \(MediaPhrases.count(completed.count, kind: kind))", bundle: .module))
        let optimal = batch.jobs.filter { $0.status == .alreadyOptimal }.count
        if optimal > 0 {
            parts.append(String(localized: "уже оптимальны: \(optimal)", bundle: .module))
        }
        let cancelled = batch.jobs.filter { $0.status == .cancelled }.count
        if cancelled > 0 {
            parts.append(String(localized: "остановлено: \(cancelled)", bundle: .module))
        }
        if !completed.isEmpty {
            switch store.deletion {
            case .deleted:
                parts.append(String(localized: "оригиналы удалены", bundle: .module))
            case .notRequested, .declined, .failed:
                parts.append(String(localized: "оригиналы сохранены", bundle: .module))
            case .inProgress:
                break
            }
        }
        return parts.joined(separator: " · ")
    }

    private func failures(_ jobs: [CompressionJob]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Не удалось сжать", bundle: .module)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.leading, 16)
            VStack(spacing: 0) {
                ForEach(jobs) { job in
                    HStack(spacing: 12) {
                        MediaThumbnail(id: job.assetID) { [thumbnails] in
                            await thumbnails.image(job.assetID, CGSize(width: 140, height: 140))
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                "\(MediaPhrases.kindTitle(job.kind)) · \(job.originalSize.formatted(.byteCount(style: .file)))",
                                bundle: .module
                            )
                            .font(.subheadline)
                            Text(job.failureMessage ?? String(localized: "Неизвестная ошибка", bundle: .module))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                    if job.id != jobs.last?.id {
                        Divider().padding(.leading, 56)
                    }
                }
                Button {
                    store.send(.retryButtonTapped)
                } label: {
                    Text("Повторить", bundle: .module)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .padding(.top, 8)
                .accessibilityIdentifier("compressionRun.retry")
            }
            .card(padding: 12, cornerRadius: 16)
        }
    }

    @ViewBuilder
    private func deletion(_ batch: CompressionBatch) -> some View {
        switch store.deletion {
        case .deleted:
            cleanupCard
        case .inProgress:
            HStack(spacing: 12) {
                ProgressView()
                Text("Удаляем оригиналы…", bundle: .module)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .card()
        case .notRequested, .declined, .failed:
            if store.canDeleteOriginals {
                deleteOriginalsCard(batch)
            }
        }
    }

    private func deleteOriginalsCard(_ batch: CompressionBatch) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                switch store.deletion {
                case .declined:
                    Text("Удаление отменено — оригиналы остались в галерее.", bundle: .module)
                case .failed(let message):
                    Text(message)
                        .foregroundStyle(.red)
                case .notRequested, .inProgress, .deleted:
                    Text(
                        "Оригиналы сохранены. Удалите их, чтобы освободить ≈ \(batch.savedBytes.formatted(.byteCount(style: .file))).",
                        bundle: .module)
                }
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            Button(role: .destructive) {
                store.send(.deleteOriginalsButtonTapped)
            } label: {
                Text("Удалить оригиналы", bundle: .module)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("compressionRun.deleteOriginals")
            Text(
                "Система спросит подтверждение один раз. С «Фото iCloud» оригиналы удалятся и на других устройствах.",
                bundle: .module
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .card()
    }

    private var cleanupCard: some View {
        HStack(alignment: .top, spacing: 12) {
            IconBadge(systemImage: "clock", size: 32)
            VStack(alignment: .leading, spacing: 6) {
                Text("Место освободится не сразу", bundle: .module)
                    .font(.subheadline.weight(.semibold))
                Text(
                    "Оригиналы 30 дней лежат в «Недавно удалённых». Чтобы освободить место сразу, очистите их в приложении «Фото».",
                    bundle: .module
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("compressionRun.deleted")
                Button {
                    store.send(.cleanupStepsButtonTapped, animation: .default)
                } label: {
                    Group {
                        if store.showsCleanupSteps {
                            Text("Скрыть инструкцию", bundle: .module)
                        } else {
                            Text("Как это сделать", bundle: .module)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("compressionRun.cleanupSteps")
                if store.showsCleanupSteps {
                    VStack(alignment: .leading, spacing: 6) {
                        step(
                            1,
                            Text(
                                "Откройте «Фото» и пролистайте вниз до раздела «Утилиты» (в iOS 17 — вкладка «Альбомы»).",
                                bundle: .module))
                        step(
                            2,
                            Text(
                                "Откройте «Недавно удалённые» и подтвердите вход с Face ID или паролем.",
                                bundle: .module))
                        step(3, Text("Нажмите «Выбрать», затем «Удалить все».", bundle: .module))
                        Button {
                            store.send(.openPhotosButtonTapped)
                        } label: {
                            Text("Открыть «Фото»", bundle: .module)
                                .font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                        .padding(.top, 4)
                    }
                    .transition(.opacity)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private func step(_ number: Int, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(number.formatted())
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .monospacedDigit()
            text
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    CompressionRunView(
        store: Store(initialState: CompressionRunFeature.State()) {
            CompressionRunFeature()
        } withDependencies: {
            $0.context = .preview
        })
}
