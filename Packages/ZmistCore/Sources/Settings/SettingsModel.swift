import Foundation
import Observation

/// Screen 17 «Settings». Every change is saved at once.
@MainActor
@Observable
public final class SettingsModel {
    public let claudeKey: KeyEntryModel
    public let sonioxKey: KeyEntryModel
    /// Work tools (1.0 spec §1.1): saved as pasted, never checked by Zmist.
    public let atlassianToken: TokenEntryModel
    public let figmaToken: TokenEntryModel
    public private(set) var settings: AppSettings
    public private(set) var loadError: String?
    public private(set) var saveError: String?

    private let store: any SettingsStore

    public init(store: any SettingsStore, vault: any KeyVault, keyChecker: any KeyChecker) {
        self.store = store
        self.claudeKey = KeyEntryModel(kind: .claudeAPIKey, vault: vault, checker: keyChecker)
        self.sonioxKey = KeyEntryModel(kind: .sonioxAPIKey, vault: vault, checker: keyChecker)
        self.atlassianToken = TokenEntryModel(kind: .atlassianToken, vault: vault)
        self.figmaToken = TokenEntryModel(kind: .figmaToken, vault: vault)
        do {
            settings = try store.loadSettings()
        } catch {
            settings = AppSettings()
            loadError = String(describing: error)
        }
    }

    public func setHotkeyHands(_ hands: HotkeyHands) { update { $0.hotkeyHands = hands } }
    public func setJSONExportFormat(_ format: JSONExportFormat) { update { $0.jsonExportFormat = format } }
    public func setKeepsHistory(_ keeps: Bool) { update { $0.keepsHistory = keeps } }
    public func setScreenshotIncludesZmist(_ includes: Bool) { update { $0.screenshotIncludesZmist = includes } }

    /// Whole dollars from the settings field; zero or less is refused.
    public func setDailyLimit(dollars: Int) {
        guard dollars > 0 else { return }
        update { $0.dailyLimit = .dollars(Double(dollars)) }
    }

    public func doubleDailyLimit(today: Date) { update { $0.dailyLimitDoubledOn = today } }
    public func declineDailyLimit(today: Date) { update { $0.dailyLimitDeclinedOn = today } }

    private func update(_ change: (inout AppSettings) -> Void) {
        // Saved settings that could not be read are not overwritten with defaults.
        guard loadError == nil else { return }
        var next = settings
        change(&next)
        do {
            try store.saveSettings(next)
            settings = next
            saveError = nil
        } catch {
            saveError = String(describing: error)
        }
    }
}
