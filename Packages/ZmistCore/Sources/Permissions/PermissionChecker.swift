import Foundation

public enum PermissionKind: Sendable, CaseIterable {
    case microphone
    /// "Screen & System Audio Recording" → system audio (process taps).
    case systemAudio
    case screenRecording
}

public enum PermissionState: Sendable, Equatable {
    case granted
    case denied
    case notAsked
}

/// Reads and requests macOS privacy permissions (1.0 spec §2.2 «Permissions»).
public protocol PermissionChecker: Sendable {
    func state(of kind: PermissionKind) async -> PermissionState
    /// Shows the system prompt when the permission was never asked.
    func request(_ kind: PermissionKind) async -> PermissionState
}

public enum PermissionSettingsLink {
    /// The System Settings pane where the user turns the permission on.
    public static func url(for kind: PermissionKind) -> URL {
        switch kind {
        case .microphone:
            URL(literal: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        case .systemAudio, .screenRecording:
            URL(literal: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        }
    }
}

/// A checker with fixed answers, for tests and previews.
public final class FixedPermissionChecker: PermissionChecker, @unchecked Sendable {
    private let lock = NSLock()
    private var states: [PermissionKind: PermissionState]
    private let grantOnRequest: Bool

    public init(states: [PermissionKind: PermissionState], grantOnRequest: Bool = true) {
        self.states = states
        self.grantOnRequest = grantOnRequest
    }

    public func setState(_ state: PermissionState, for kind: PermissionKind) {
        lock.withLock { states[kind] = state }
    }

    public func state(of kind: PermissionKind) async -> PermissionState {
        lock.withLock { states[kind] ?? .notAsked }
    }

    public func request(_ kind: PermissionKind) async -> PermissionState {
        lock.withLock {
            let current = states[kind] ?? .notAsked
            guard current == .notAsked else { return current }
            let answer: PermissionState = grantOnRequest ? .granted : .denied
            states[kind] = answer
            return answer
        }
    }
}
