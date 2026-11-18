import Foundation
import Testing

@testable import SpacelyCore

struct ErrorLogSummaryTests {
    private struct Shortage: Error {
        var bytes: Int
    }

    @Test
    func swiftErrorShowsTypeAndCase() {
        #expect(
            CompressionError.invalidResult("Пропал звук").logSummary
                == #"CompressionError.invalidResult("Пропал звук")"#)
        #expect(LibraryError.deletionDeclined.logSummary == "LibraryError.deletionDeclined")
        #expect(Shortage(bytes: 5).logSummary == "Shortage(bytes: 5)")
        #expect(CancellationError().logSummary == "CancellationError()")
    }

    @Test
    func systemErrorHidesPathsButKeepsUnderlyingCodes() {
        let error = NSError(
            domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError,
            userInfo: [
                NSFilePathErrorKey: "/tmp/IMG_1234.MOV",
                NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)),
            ])
        #expect(error.logSummary == "NSCocoaErrorDomain 260 ← NSPOSIXErrorDomain 2")
    }

    @Test
    func bridgedErrorStructsAreSystemErrors() {
        let cocoa = CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "/tmp/IMG_1234.MOV"])
        #expect(cocoa.logSummary == "NSCocoaErrorDomain 4")
        #expect((cocoa as any Error).logSummary == "NSCocoaErrorDomain 4")
        #expect(URLError(.notConnectedToInternet).logSummary == "NSURLErrorDomain -1009")
    }
}
