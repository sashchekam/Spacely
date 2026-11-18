import Foundation
import TestSupport
import Testing

@testable import SpacelyCore

/// Снимок для виджетов повторяет суммы обзора и читается виджетом другой версии.
struct WidgetSnapshotTests {
    @Test func takesSumsFromLibrarySummary() {
        let items: [MediaItem] = [
            .sampleVideo(id: "v1"), .sampleVideo(id: "v2", fileSize: 900_000_000), .sampleScreenshot(id: "s1"),
        ]
        let summary = LibrarySummary(items: items)
        let snapshot = WidgetSnapshot(access: .limited, summary: summary)

        #expect(snapshot.access == .limited)
        #expect(snapshot.freeableBytes == summary.selected.savedBytes)
        #expect(snapshot.freeableBytes > 0)
        #expect(snapshot.categories.map(\.category) == MediaCategory.allCases)
        for category in MediaCategory.allCases {
            #expect(snapshot.freeableBytes(in: category) == summary[category].selected.savedBytes)
        }
    }

    @Test func missingCategoryHasNothingToFree() {
        #expect(WidgetSnapshot(access: .denied).freeableBytes(in: .videos) == 0)
    }

    @Test func codableRoundTrip() throws {
        let data = try JSONEncoder().encode(WidgetSnapshot.preview)
        #expect(try JSONDecoder().decode(WidgetSnapshot.self, from: data) == .preview)
    }

    /// Поля, которых эта версия не знает (снимок новой версии приложения), не мешают чтению.
    @Test func ignoresUnknownFields() throws {
        let json = Data(
            #"{"access": "full", "freeableBytes": 42, "categories": [], "queue": {"finished": 1}}"#.utf8)
        let snapshot = try JSONDecoder().decode(WidgetSnapshot.self, from: json)
        #expect(snapshot == WidgetSnapshot(access: .full, freeableBytes: 42))
    }
}
