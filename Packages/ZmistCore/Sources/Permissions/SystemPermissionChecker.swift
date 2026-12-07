import AVFoundation
import CoreGraphics

/// The real checker. System audio has no public status API, so it is asked
/// of a probe that the audio capture module provides.
public struct SystemPermissionChecker: PermissionChecker {
    private let systemAudioProbe: any SystemAudioPermissionProbe

    public init(systemAudioProbe: any SystemAudioPermissionProbe) {
        self.systemAudioProbe = systemAudioProbe
    }

    public func state(of kind: PermissionKind) async -> PermissionState {
        switch kind {
        case .microphone:
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: return .granted
            case .notDetermined: return .notAsked
            case .denied, .restricted: return .denied
            @unknown default: return .denied
            }
        case .systemAudio:
            return await systemAudioProbe.currentState()
        case .screenRecording:
            return CGPreflightScreenCaptureAccess() ? .granted : .notAsked
        }
    }

    public func request(_ kind: PermissionKind) async -> PermissionState {
        switch kind {
        case .microphone:
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            return granted ? .granted : .denied
        case .systemAudio:
            return await systemAudioProbe.requestAccess()
        case .screenRecording:
            return CGRequestScreenCaptureAccess() ? .granted : .denied
        }
    }
}

/// Finds out whether Zmist may record other apps' audio.
public protocol SystemAudioPermissionProbe: Sendable {
    func currentState() async -> PermissionState
    func requestAccess() async -> PermissionState
}
