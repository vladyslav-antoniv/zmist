import Foundation
import Testing
@testable import ZmistCore

struct ObjCExceptionTests {
    @Test func anExceptionBecomesAnErrorInsteadOfEndingTheApp() {
        #expect(throws: AudioCaptureError.raised(operation: "installTap", reason: "format mismatch")) {
            try ObjCExceptions.catching("installTap") {
                NSException(name: .invalidArgumentException, reason: "format mismatch").raise()
            }
        }
    }

    @Test func aBlockThatRaisesNothingRunsOnce() throws {
        var runs = 0
        try ObjCExceptions.catching("installTap") { runs += 1 }
        #expect(runs == 1)
    }
}
