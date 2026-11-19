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

    /// A generic context where `Self == any Error`, as with an `NSError` from Objective-C (Firebase): the summary must
    /// still come from the dynamic type.
    @Test
    func errorInAnyErrorContextUsesDynamicType() {
        let firebase = NSError(
            domain: "com.google.remoteconfig.ErrorDomain", code: 8003,
            userInfo: [NSLocalizedDescriptionKey: "Failed: https://example.com/projects/spacely"])
        #expect(AnyErrorBox(error: firebase).summary == "com.google.remoteconfig.ErrorDomain 8003")
        #expect(AnyErrorBox(error: LibraryError.deletionDeclined).summary == "LibraryError.deletionDeclined")
    }

    private struct AnyErrorBox {
        var error: any Error
        var summary: String { Self.summary(of: error) }

        /// `E` is `any Error` here, not the opened type.
        private static func summary<E: Error>(of error: E) -> String { error.logSummary }
    }
}
