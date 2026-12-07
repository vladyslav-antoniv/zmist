import Testing
@testable import ZmistCore

@MainActor
struct OnboardingModelTests {
    private func makeModel(
        permissions: FixedPermissionChecker,
        vault: InMemoryKeyVault = InMemoryKeyVault(),
        settings: InMemorySettingsStore = InMemorySettingsStore()
    ) -> OnboardingModel {
        OnboardingModel(
            permissions: permissions, vault: vault,
            keyChecker: ScriptedKeyChecker(["claude-key-0001": .works, "soniox-key-0001": .works]),
            settings: settings
        )
    }

    @Test func withoutSystemAudioTheUserCannotPassTheFirstStep() async {
        let model = makeModel(permissions: FixedPermissionChecker(states: [.microphone: .granted, .systemAudio: .denied]))
        await model.requestAudioPermissions()
        model.goNext()
        #expect(model.step == .permissions)
        #expect(!model.canGoNext)
    }

    @Test func permissionsNeverAskedAreRequestedAndThenLetTheUserThrough() async {
        let model = makeModel(permissions: FixedPermissionChecker(states: [:], grantOnRequest: true))
        await model.requestAudioPermissions()
        model.goNext()
        #expect(model.step == .keys)
    }

    @Test func checkAgainPicksUpAPermissionGrantedInSystemSettings() async {
        let permissions = FixedPermissionChecker(states: [.microphone: .granted, .systemAudio: .denied])
        let model = makeModel(permissions: permissions)
        await model.requestAudioPermissions()
        permissions.setState(.granted, for: .systemAudio)
        await model.refreshPermissions()
        #expect(model.canGoNext)
    }

    @Test func theKeysStepNeedsBothKeysToWork() async {
        let model = makeModel(permissions: FixedPermissionChecker(states: [.microphone: .granted, .systemAudio: .granted]))
        await model.requestAudioPermissions()
        model.goNext()
        model.claudeKey.draft = "claude-key-0001"
        await model.claudeKey.checkDraft()
        #expect(!model.canGoNext)
        model.sonioxKey.draft = "soniox-key-0001"
        await model.sonioxKey.checkDraft()
        model.goNext()
        #expect(model.step == .firstSpace)
    }

    @Test func keysSavedOnAnEarlierLaunchCountAsReady() async {
        let vault = InMemoryKeyVault(secrets: [.claudeAPIKey: "a-saved-key-1", .sonioxAPIKey: "b-saved-key-2"])
        let model = makeModel(permissions: FixedPermissionChecker(states: [.microphone: .granted, .systemAudio: .granted]), vault: vault)
        #expect(model.keysReady)
    }

    @Test func finishingIsRemembered() throws {
        let settings = InMemorySettingsStore()
        let model = makeModel(permissions: FixedPermissionChecker(states: [:]), settings: settings)
        try model.finish()
        #expect(try settings.loadSettings().finishedOnboarding)
    }
}
