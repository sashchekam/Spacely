import Foundation
import SpacelyCore
import Testing

@testable import WidgetData

/// Что показывает виджет «Можно освободить» в зависимости от снимка и его возраста.
struct SavingsWidgetContentTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func record(_ snapshot: WidgetSnapshot, age: TimeInterval = 0) -> WidgetSnapshotStore.Record {
        WidgetSnapshotStore.Record(snapshot: snapshot, date: now.addingTimeInterval(-age))
    }

    @Test func withoutSnapshotInvitesToOpenApp() {
        #expect(SavingsWidgetContent(record: nil, now: now) == .welcome)
    }

    @Test func accessNotRequestedInvitesToOpenApp() {
        #expect(SavingsWidgetContent(record: record(WidgetSnapshot(access: .notDetermined)), now: now) == .welcome)
    }

    @Test(arguments: [LibraryAccess.denied, .restricted])
    func deniedAccessHasNoSums(access: LibraryAccess) {
        #expect(SavingsWidgetContent(record: record(WidgetSnapshot(access: access)), now: now) == .noAccess)
    }

    @Test(arguments: [LibraryAccess.full, .limited])
    func freshSnapshotShowsSums(access: LibraryAccess) {
        var snapshot = WidgetSnapshot.preview
        snapshot.access = access
        let content = SavingsWidgetContent(record: record(snapshot, age: 60), now: now)
        #expect(content == .summary(snapshot, staleSince: nil))
    }

    @Test func weekOldSnapshotIsMarkedWithItsDate() {
        let old = record(.preview, age: SavingsWidgetContent.staleInterval)
        #expect(SavingsWidgetContent(record: old, now: now) == .summary(.preview, staleSince: old.date))

        let almost = record(.preview, age: SavingsWidgetContent.staleInterval - 1)
        #expect(SavingsWidgetContent(record: almost, now: now) == .summary(.preview, staleSince: nil))
    }
}
