import Foundation
import Testing
@testable import ZmistCore

@MainActor
struct SettingsModelTests {
    struct BrokenStore: SettingsStore {
        struct Unreadable: Error {}
        let saved = InMemorySettingsStore()
        func loadSettings() throws -> AppSettings { throw Unreadable() }
        func saveSettings(_ settings: AppSettings) throws { try saved.saveSettings(settings) }
    }

    @Test func unreadableSettingsAreReportedAndNotOverwrittenWithDefaults() throws {
        let store = BrokenStore()
        let model = SettingsModel(store: store, vault: InMemoryKeyVault(), keyChecker: ScriptedKeyChecker([:]))
        model.setHotkeyHands(.left)
        #expect(model.loadError != nil)
        #expect(try store.saved.loadSettings() == AppSettings())
    }

    @Test func aDailyLimitOfZeroIsRefused() {
        let store = InMemorySettingsStore()
        let model = SettingsModel(store: store, vault: InMemoryKeyVault(), keyChecker: ScriptedKeyChecker([:]))
        model.setDailyLimit(dollars: 0)
        #expect(model.settings.dailyLimit == Budgets.defaultDailyLimit)
    }

    @Test func settingsSavedByAnOlderBuildStillLoad() throws {
        var saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSettings(hotkeyHands: .left, keepsHistory: false))) as? [String: Any]
        saved?.removeValue(forKey: "screenshotIncludesZmist")
        let old = try JSONSerialization.data(withJSONObject: try #require(saved))
        let loaded = try JSONDecoder().decode(AppSettings.self, from: old)
        #expect(loaded == AppSettings(hotkeyHands: .left, keepsHistory: false))
    }

    @Test func aMalformedSavedValueStillFailsToLoad() {
        let broken = Data(#"{"hotkeyHands": 5}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(AppSettings.self, from: broken) }
    }

    @Test func settingsSurviveARelaunch() throws {
        let defaults = UserDefaults(suiteName: "zmist.tests.\(UUID().uuidString)")!
        let store = UserDefaultsSettingsStore(defaults: defaults)
        let model = SettingsModel(store: store, vault: InMemoryKeyVault(), keyChecker: ScriptedKeyChecker([:]))
        model.setDailyLimit(dollars: 12)
        model.setJSONExportFormat(.full)
        let reloaded = try store.loadSettings()
        #expect(reloaded.dailyLimit == .dollars(12))
        #expect(reloaded.jsonExportFormat == .full)
    }
}
