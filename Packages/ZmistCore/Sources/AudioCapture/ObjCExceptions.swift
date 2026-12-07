import CObjCException
import Foundation

enum ObjCExceptions {
    /// Runs `body`; an Objective-C exception it raises is thrown as `AudioCaptureError.raised`.
    static func catching(_ operation: String, _ body: () -> Void) throws {
        do {
            try ZMObjCException.catch(body)
        } catch {
            throw AudioCaptureError.raised(operation: operation, reason: error.localizedDescription)
        }
    }
}
