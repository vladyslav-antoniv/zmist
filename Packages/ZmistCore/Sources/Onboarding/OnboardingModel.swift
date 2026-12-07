import Foundation
import Observation

public enum OnboardingStep: Int, Sendable, CaseIterable {
    case permissions = 1
    case keys
    case firstSpace

    public static let count = allCases.count
}

/// First launch (screens 1 and 2): permissions, two keys, the first space.
/// The user cannot pass the first step without both audio permissions
/// (1.0 spec §2.2 «Permissions»).
@MainActor
@Observable
public final class OnboardingModel {
    public private(set) var step: OnboardingStep = .permissions
    public private(set) var microphone: PermissionState = .notAsked
    public private(set) var systemAudio: PermissionState = .notAsked
    public let claudeKey: KeyEntryModel
    public let sonioxKey: KeyEntryModel
    public private(set) var isFinished = false

    private let permissions: any PermissionChecker
    private let settings: any SettingsStore

    public init(
        permissions: any PermissionChecker,
        vault: any KeyVault,
        keyChecker: any KeyChecker,
        settings: any SettingsStore
    ) {
        self.permissions = permissions
        self.settings = settings
        self.claudeKey = KeyEntryModel(kind: .claudeAPIKey, vault: vault, checker: keyChecker)
        self.sonioxKey = KeyEntryModel(kind: .sonioxAPIKey, vault: vault, checker: keyChecker)
    }

    public var audioPermissionsGranted: Bool {
        microphone == .granted && systemAudio == .granted
    }

    public var keysReady: Bool {
        isReady(claudeKey) && isReady(sonioxKey)
    }

    public var canGoNext: Bool {
        switch step {
        case .permissions: audioPermissionsGranted
        case .keys: keysReady
        case .firstSpace: true
        }
    }

    /// Reads both audio permissions and asks for the ones never asked.
    public func requestAudioPermissions() async {
        microphone = await permissions.state(of: .microphone)
        if microphone == .notAsked { microphone = await permissions.request(.microphone) }
        systemAudio = await permissions.state(of: .systemAudio)
        if systemAudio == .notAsked { systemAudio = await permissions.request(.systemAudio) }
    }

    /// "Check again" after the user visited System Settings.
    public func refreshPermissions() async {
        microphone = await permissions.state(of: .microphone)
        systemAudio = await permissions.state(of: .systemAudio)
    }

    public func goNext() {
        guard canGoNext, let next = OnboardingStep(rawValue: step.rawValue + 1) else { return }
        step = next
    }

    public func goBack() {
        guard let previous = OnboardingStep(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    /// Called once the first space exists, or when the user skips creating it.
    public func finish() throws {
        var current = try settings.loadSettings()
        current.finishedOnboarding = true
        try settings.saveSettings(current)
        isFinished = true
    }

    /// A key saved earlier counts as ready; a new draft must pass the check.
    private func isReady(_ key: KeyEntryModel) -> Bool {
        key.checkState.works || (key.draft.isEmpty && key.savedKeyMask != nil)
    }
}
