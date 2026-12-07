import Foundation

/// Asks the TCC framework about `kTCCServiceAudioCapture`. macOS has no public
/// API for this permission (docs/decisions/2026-12-01-system-audio-permission.md).
/// If the private symbols are missing, the state reads as "not asked" and the
/// first recording shows the system prompt instead.
public struct TCCSystemAudioProbe: SystemAudioPermissionProbe {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    // TCC calls the block after the user answers the dialog, so it must be @escaping.
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    private static let service = "kTCCServiceAudioCapture"
    private static let frameworkPath = "/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC"

    public init() {}

    public func currentState() async -> PermissionState {
        guard let preflight: Preflight = Self.symbol(named: "TCCAccessPreflight") else { return .notAsked }
        switch preflight(Self.service as CFString, nil) {
        case 0: return .granted
        case 1: return .denied
        default: return .notAsked
        }
    }

    public func requestAccess() async -> PermissionState {
        guard let request: Request = Self.symbol(named: "TCCAccessRequest") else { return .notAsked }
        return await withCheckedContinuation { continuation in
            request(Self.service as CFString, nil) { granted in
                continuation.resume(returning: granted ? .granted : .denied)
            }
        }
    }

    private static func symbol<T>(named name: String) -> T? {
        guard let handle = dlopen(frameworkPath, RTLD_NOW), let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }
}
