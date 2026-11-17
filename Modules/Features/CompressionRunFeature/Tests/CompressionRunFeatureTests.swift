import ComposableArchitecture
import Foundation
import SpacelyCore
import Testing

@testable import CompressionRunFeature

@MainActor
struct CompressionRunFeatureTests {
    static func queue(
        _ status: CompressionQueueState.Status, saveMode: SaveMode, statuses: [CompressionJob.Status] = [.completed]
    ) -> CompressionQueueState {
        let jobs = statuses.enumerated().map { index, status in
            CompressionJob(
                id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(index)")!, assetID: "a\(index)",
                kind: .video, status: status, originalSize: 400, resultSize: status == .completed ? 100 : nil)
        }
        let batch = CompressionBatch(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!, createdAt: Date(timeIntervalSince1970: 0),
            settings: CompressionSettings(), saveMode: saveMode, jobs: jobs)
        return CompressionQueueState(status: status, batch: batch)
    }

    nonisolated static let now = Date(timeIntervalSince1970: 1_000)

    @Test func replaceModeDeletesOriginalsOnceWhenFinished() async {
        let deletions = LockIsolated(0)
        let store = TestStore(initialState: CompressionRunFeature.State()) {
            CompressionRunFeature()
        } withDependencies: {
            $0.compressionQueue.deleteOriginals = { deletions.withValue { $0 += 1 } }
            $0.date.now = Self.now
        }

        await store.send(.queueUpdated(Self.queue(.running, saveMode: .replace, statuses: [.running]))) {
            $0.queue = Self.queue(.running, saveMode: .replace, statuses: [.running])
            $0.progressStart = CompressionRunFeature.ProgressStart(date: Self.now, fraction: 0)
        }
        await store.send(.queueUpdated(Self.queue(.finished, saveMode: .replace))) {
            $0.queue = Self.queue(.finished, saveMode: .replace)
            $0.progressStart = nil
        }
        await store.receive(\.deleteOriginalsButtonTapped) {
            $0.deletion = .inProgress
        }
        await store.receive(\.deletionFinished) {
            $0.deletion = .deleted
        }
        // Повторная публикация того же состояния не спрашивает ещё раз.
        await store.send(.queueUpdated(Self.queue(.finished, saveMode: .replace)))
        #expect(deletions.value == 1)
        #expect(store.state.savedBytes == 300)
    }

    @Test func declinedDeletionLeavesButton() async {
        let declines = LockIsolated(true)
        let store = TestStore(initialState: CompressionRunFeature.State()) {
            CompressionRunFeature()
        } withDependencies: {
            $0.compressionQueue.deleteOriginals = {
                if declines.value { throw LibraryError.deletionDeclined }
            }
        }

        await store.send(.queueUpdated(Self.queue(.finished, saveMode: .replace))) {
            $0.queue = Self.queue(.finished, saveMode: .replace)
        }
        await store.receive(\.deleteOriginalsButtonTapped) {
            $0.deletion = .inProgress
        }
        await store.receive(\.deletionFinished) {
            $0.deletion = .declined
        }
        #expect(store.state.canDeleteOriginals)

        declines.setValue(false)
        await store.send(.deleteOriginalsButtonTapped) {
            $0.deletion = .inProgress
        }
        await store.receive(\.deletionFinished) {
            $0.deletion = .deleted
        }
    }

    @Test func copyModeKeepsOriginalsUntilAsked() async {
        let store = TestStore(initialState: CompressionRunFeature.State()) { CompressionRunFeature() }
        await store.send(.queueUpdated(Self.queue(.finished, saveMode: .copy))) {
            $0.queue = Self.queue(.finished, saveMode: .copy)
        }
        #expect(store.state.canDeleteOriginals)
    }

    @Test func nothingToDeleteWithoutCompressedFiles() async {
        let store = TestStore(initialState: CompressionRunFeature.State()) { CompressionRunFeature() }
        let queue = Self.queue(.finished, saveMode: .replace, statuses: [.failed, .alreadyOptimal])
        await store.send(.queueUpdated(queue)) {
            $0.queue = queue
        }
        #expect(!store.state.canDeleteOriginals)
    }

    @Test func doneClosesFinishedBatch() async {
        let closed = LockIsolated(false)
        let dismissed = LockIsolated(false)
        let store = TestStore(initialState: CompressionRunFeature.State(queue: Self.queue(.finished, saveMode: .copy)))
        {
            CompressionRunFeature()
        } withDependencies: {
            $0.compressionQueue.close = { closed.setValue(true) }
            $0.dismiss = DismissEffect { dismissed.setValue(true) }
        }
        await store.send(.doneButtonTapped)
        #expect(closed.value)
        #expect(dismissed.value)
    }

    @Test func doneWhileRunningKeepsQueueWorking() async {
        let dismissed = LockIsolated(false)
        // close не подменён: обращение к нему провалит тест.
        let store = TestStore(
            initialState: CompressionRunFeature.State(
                queue: Self.queue(.running, saveMode: .copy, statuses: [.running]))
        ) {
            CompressionRunFeature()
        } withDependencies: {
            $0.dismiss = DismissEffect { dismissed.setValue(true) }
        }
        await store.send(.doneButtonTapped)
        #expect(dismissed.value)
    }

    @Test func buttonsCallQueue() async {
        let calls = LockIsolated<[String]>([])
        let store = TestStore(initialState: CompressionRunFeature.State()) {
            CompressionRunFeature()
        } withDependencies: {
            $0.compressionQueue.resume = { calls.withValue { $0.append("resume") } }
            $0.compressionQueue.cancel = { calls.withValue { $0.append("cancel") } }
            $0.compressionQueue.retryFailed = { calls.withValue { $0.append("retry") } }
        }
        await store.send(.resumeButtonTapped)
        await store.send(.cancelButtonTapped) {
            $0.isCancelConfirmationPresented = true
        }
        await store.send(.cancelConfirmed) {
            $0.isCancelConfirmationPresented = false
        }
        await store.send(.retryButtonTapped)
        await store.finish()
        #expect(calls.value == ["resume", "cancel", "retry"])
    }

    /// «Осталось ≈ …»: скорость считается от начала (или продолжения) сжатия; первые секунды — без оценки.
    @Test func remainingTimeFollowsProgress() async {
        let now = LockIsolated(Self.now)
        let store = TestStore(initialState: CompressionRunFeature.State()) {
            CompressionRunFeature()
        } withDependencies: {
            $0.date = DateGenerator { now.value }
        }
        var queue = Self.queue(.running, saveMode: .copy, statuses: [.running, .pending])
        await store.send(.queueUpdated(queue)) {
            $0.queue = queue
            $0.progressStart = CompressionRunFeature.ProgressStart(date: Self.now, fraction: 0)
        }

        // Через минуту готова четверть: осталось ещё три минуты.
        now.setValue(Self.now.addingTimeInterval(60))
        queue.activeJobs = [queue.batch!.jobs[0].id: .compressing(0.5)]
        await store.send(.queueUpdated(queue)) {
            $0.queue = queue
            $0.remaining = .seconds(180)
        }

        // Пауза сбрасывает оценку; после продолжения скорость считается заново.
        queue.status = .paused(.overheated)
        await store.send(.queueUpdated(queue)) {
            $0.queue = queue
            $0.progressStart = nil
            $0.remaining = nil
        }
        queue.status = .running
        await store.send(.queueUpdated(queue)) {
            $0.queue = queue
            $0.progressStart = CompressionRunFeature.ProgressStart(
                date: Self.now.addingTimeInterval(60), fraction: 0.25)
        }
    }

    @Test func remainingNeedsTimeAndProgress() {
        let start = CompressionRunFeature.ProgressStart(date: Self.now, fraction: 0.1)
        #expect(CompressionRunFeature.remaining(from: start, now: Self.now.addingTimeInterval(4), fraction: 0.5) == nil)
        #expect(
            CompressionRunFeature.remaining(from: start, now: Self.now.addingTimeInterval(60), fraction: 0.11) == nil)
        let fromZero = CompressionRunFeature.ProgressStart(date: Self.now, fraction: 0)
        #expect(
            CompressionRunFeature.remaining(from: fromZero, now: Self.now.addingTimeInterval(10), fraction: 0.5)
                == .seconds(10))
    }
}
