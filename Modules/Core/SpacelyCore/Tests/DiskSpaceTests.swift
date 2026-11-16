import Testing

@testable import SpacelyCore

/// Проверка места перед обработкой файла (спецификация, «Порядок обработки одного файла», шаг 1).
struct DiskSpaceTests {
    let megabyte: Int64 = 1_000_000

    @Test func requiredSpaceIsResultPlusReserve() {
        #expect(CompressionRules.requiredFreeSpace(estimatedResultSize: 40 * megabyte) == 540 * megabyte)
    }

    @Test func downloadFromICloudNeedsRoomForOriginal() {
        let required = CompressionRules.requiredFreeSpace(
            estimatedResultSize: 40 * megabyte, downloadSize: 400 * megabyte)
        #expect(required == 940 * megabyte)
    }

    @Test func negativeSizesAreIgnored() {
        #expect(CompressionRules.requiredFreeSpace(estimatedResultSize: -1, downloadSize: -5) == 500 * megabyte)
    }

    @Test func enoughSpacePasses() throws {
        try DiskSpaceProvider.fixed(540 * megabyte).ensureSpace(estimatedResultSize: 40 * megabyte)
    }

    @Test func notEnoughSpaceThrowsWithNumbers() {
        #expect(throws: LibraryError.insufficientSpace(required: 940 * megabyte, available: 900 * megabyte)) {
            try DiskSpaceProvider.fixed(900 * megabyte)
                .ensureSpace(estimatedResultSize: 40 * megabyte, downloadSize: 400 * megabyte)
        }
    }

    @Test func liveProviderReadsVolume() throws {
        #expect(try DiskSpaceProvider.live.availableCapacity() > 0)
    }
}
