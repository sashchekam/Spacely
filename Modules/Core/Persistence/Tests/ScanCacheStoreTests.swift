import Foundation
import SpacelyCore
import SwiftData
import TestSupport
import Testing

@testable import Persistence

extension PersistenceTests {
    struct ScanCacheStoreTests {
        let store: ScanCacheStore

        init() throws {
            store = ScanCacheStore(modelContainer: try TestContainer.empty())
        }

        @Test func upsertInsertsAndRoundTripsAllFields() async throws {
            let video = MediaItem.sampleVideo(id: "v1", traits: [.hdr, .slowMotion])
            var photo = MediaItem.samplePhoto(id: "p1", format: .raw, traits: [.livePhoto, .compressedBySpacely])
            photo.isFileSizeEstimated = true
            photo.creationDate = nil

            try await store.upsert([video, photo])

            #expect(try await store.count() == 2)
            let items = try await store.items().sorted { $0.id < $1.id }
            #expect(items == [photo, video])
        }

        @Test func itemsByIDs() async throws {
            try await store.upsert([.sampleVideo(id: "v1"), .samplePhoto(id: "p1"), .sampleScreenshot(id: "s1")])
            let found = try await store.items(ids: ["s1", "v1", "missing"])
            #expect(Set(found.map(\.id)) == ["s1", "v1"])
            #expect(try await store.items(ids: []).isEmpty)
        }

        @Test func upsertUpdatesExisting() async throws {
            try await store.upsert([.sampleVideo(id: "v1", fileSize: 400_000_000)])
            var changed = MediaItem.sampleVideo(id: "v1", fileSize: 900_000_000, traits: .edited)
            changed.duration = 120
            try await store.upsert([changed, .samplePhoto(id: "p1")])

            #expect(try await store.count() == 2)
            let items = try await store.items()
            #expect(items.first { $0.id == "v1" } == changed)
        }

        @Test func removeByIDsAndAll() async throws {
            try await store.upsert((1...5).map { MediaItem.samplePhoto(id: "p\($0)") })
            try await store.remove(ids: ["p2", "p4", "missing"])
            #expect(Set(try await store.items().map(\.id)) == ["p1", "p3", "p5"])

            try await store.removeAll()
            #expect(try await store.count() == 0)
        }

        @Test func emptyOperationsAreNoOps() async throws {
            try await store.upsert([])
            try await store.remove(ids: [])
            #expect(try await store.items().isEmpty)
        }
    }
}
