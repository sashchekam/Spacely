import ComposableArchitecture
import CoreGraphics
import Foundation
import SpacelyCore
import TestSupport
import Testing

@testable import ComparisonFeature

@MainActor
struct ComparisonFeatureTests {
    nonisolated static let video = MediaItem.sampleVideo(id: "video", duration: 60)
    nonisolated static let photo = MediaItem.samplePhoto(id: "photo", format: .jpeg, fileSize: 4_000_000)

    static func frames(time: TimeInterval = 0) -> ComparisonFrames {
        let context = CGContext(
            data: nil, width: 4, height: 3, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = context.makeImage()!
        return ComparisonFrames(original: image, compressed: image, time: time)
    }

    func makeStore(
        _ state: @autoclosure () -> ComparisonFeature.State,
        dependencies: (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<ComparisonFeature> {
        let initial = withDependencies {
            $0.defaultFileStorage = .inMemory
        } operation: {
            state()
        }
        return TestStore(initialState: initial) {
            ComparisonFeature()
        } withDependencies: {
            $0.defaultFileStorage = .inMemory
            dependencies(&$0)
        }
    }

    @Test func findsItemThroughScannerAndLoadsVideoFrameInTheMiddle() async {
        let requested = LockIsolated<[TimeInterval]>([])
        let frames = Self.frames(time: 30)
        let store = makeStore(ComparisonFeature.State(itemID: "video")) {
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .updating, items: [Self.photo]))
                    continuation.yield(LibraryScan(phase: .upToDate, items: [Self.photo, Self.video]))
                    continuation.finish()
                }
            }
            $0.comparison.frames = { item, _, time in
                requested.withValue { $0.append(time) }
                #expect(item == Self.video)
                return frames
            }
        }

        await store.send(.task)
        await store.receive(\.itemLoaded) {
            $0.item = Self.video
            $0.time = 30
            $0.isLoading = true
        }
        await store.receive(\.framesLoaded) {
            $0.isLoading = false
            $0.frames = frames
        }
        #expect(requested.value == [30])
        #expect(store.state.originalDescription == "4K · \(Int64(400_000_000).formatted(.byteCount(style: .file)))")
        #expect(store.state.resultDescription?.hasPrefix("1080p · HEVC · ≈ ") == true)
    }

    @Test func missingItemIsReported() async {
        let store = makeStore(ComparisonFeature.State(itemID: "gone")) {
            $0.libraryScanner.updates = {
                AsyncStream { continuation in
                    continuation.yield(LibraryScan(phase: .upToDate, items: [Self.photo]))
                    continuation.finish()
                }
            }
        }
        await store.send(.task)
        await store.receive(\.itemLoaded) {
            $0.isMissing = true
        }
    }

    @Test func movedTimelineReloadsFrameAfterRelease() async {
        var state = ComparisonFeature.State(itemID: "video", item: Self.video)
        state.frames = Self.frames(time: 30)
        let next = Self.frames(time: 10)
        let recorder = AnalyticsRecorder()
        let store = makeStore(state) {
            $0.analytics = recorder.client
            $0.comparison.frames = { _, _, time in
                #expect(time == 10)
                return next
            }
        }

        // Released at the same position: nothing to compress.
        await store.send(.timeCommitted)
        await store.send(.binding(.set(\.time, 10))) {
            $0.time = 10
        }
        #expect(!store.state.isFrameCurrent)
        await store.send(.timeCommitted) {
            $0.isLoading = true
        }
        await store.receive(\.framesLoaded) {
            $0.isLoading = false
            $0.frames = next
        }
        await store.finish()
        #expect(recorder.events.isEmpty)
        #expect(store.state.isFrameCurrent)
    }

    @Test func failureShowsMessageAndRetryLoadsAgain() async {
        let recorder = AnalyticsRecorder()
        let attempts = LockIsolated(0)
        let frames = Self.frames()
        let store = makeStore(ComparisonFeature.State(itemID: "photo", item: Self.photo)) {
            $0.analytics = recorder.client
            $0.comparison.frames = { _, _, _ in
                attempts.withValue { $0 += 1 }
                if attempts.value == 1 { throw LibraryError.assetNotFound }
                return frames
            }
        }

        await store.send(.task) {
            $0.isLoading = true
        }
        await store.receive(\.framesLoaded) {
            $0.isLoading = false
            $0.errorMessage = "Файла больше нет в галерее"
        }
        await store.send(.retryButtonTapped) {
            $0.isLoading = true
            $0.errorMessage = nil
        }
        await store.receive(\.framesLoaded) {
            $0.isLoading = false
            $0.frames = frames
        }
        await store.finish()
        #expect(
            recorder.events == [
                .comparisonPreviewFailed(.photo, error: LibraryError.assetNotFound), .comparisonPreviewReady(.photo),
            ])
        #expect(store.state.originalDescription?.hasPrefix("12 Мп · JPEG · ") == true)
        #expect(store.state.resultDescription?.hasPrefix("12 Мп · HEIC · ≈ ") == true)
    }

    @Test func dividerStaysWithinFrame() async {
        let store = makeStore(ComparisonFeature.State(itemID: "photo", item: Self.photo))
        await store.send(.binding(.set(\.position, 1.4))) {
            $0.position = 1
        }
        await store.send(.binding(.set(\.position, -0.2))) {
            $0.position = 0
        }
    }

    @Test func resolutionLabels() {
        #expect(ComparisonDescription.resolution(3840, 2160) == "4K")
        #expect(ComparisonDescription.resolution(1080, 1920) == "1080p")
        #expect(ComparisonDescription.resolution(1280, 720) == "720p")
        #expect(ComparisonDescription.megapixels(8064, 6048) == "48 Мп")
        #expect(ComparisonDescription.megapixels(4032, 3024) == "12 Мп")
    }
}
