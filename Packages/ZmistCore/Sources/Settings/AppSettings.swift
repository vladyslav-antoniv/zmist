import Foundation

public enum JSONExportFormat: String, Codable, Sendable, CaseIterable {
    case simple, full
}

/// What the user sets on screen 17 «Settings». Keys live in the Keychain, not here.
public struct AppSettings: Codable, Sendable, Equatable {
    public var hotkeyHands: HotkeyHands
    public var dailyLimit: Money
    public var jsonExportFormat: JSONExportFormat
    public var keepsHistory: Bool
    public var finishedOnboarding: Bool
    /// The day the user answered "Yes, double it".
    public var dailyLimitDoubledOn: Date?
    /// The day the user answered "No": answers stay off until tomorrow.
    public var dailyLimitDeclinedOn: Date?
    /// A whole-screen screenshot keeps Zmist's own windows (1.0 spec §4.7).
    public var screenshotIncludesZmist: Bool
    /// The "share a window, not the screen" reminder was shown (§6.3, once).
    public var shareWindowReminderShown: Bool

    public init(
        hotkeyHands: HotkeyHands = .both,
        dailyLimit: Money = Budgets.defaultDailyLimit,
        jsonExportFormat: JSONExportFormat = .simple,
        keepsHistory: Bool = true,
        finishedOnboarding: Bool = false,
        screenshotIncludesZmist: Bool = false,
        shareWindowReminderShown: Bool = false
    ) {
        self.hotkeyHands = hotkeyHands
        self.dailyLimit = dailyLimit
        self.jsonExportFormat = jsonExportFormat
        self.keepsHistory = keepsHistory
        self.finishedOnboarding = finishedOnboarding
        self.screenshotIncludesZmist = screenshotIncludesZmist
        self.shareWindowReminderShown = shareWindowReminderShown
    }

    /// Settings saved by an older build lack the newer keys; those take
    /// their defaults. A key that is there but malformed still throws.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        hotkeyHands = try container.decodeIfPresent(HotkeyHands.self, forKey: .hotkeyHands) ?? defaults.hotkeyHands
        dailyLimit = try container.decodeIfPresent(Money.self, forKey: .dailyLimit) ?? defaults.dailyLimit
        jsonExportFormat = try container.decodeIfPresent(JSONExportFormat.self, forKey: .jsonExportFormat) ?? defaults.jsonExportFormat
        keepsHistory = try container.decodeIfPresent(Bool.self, forKey: .keepsHistory) ?? defaults.keepsHistory
        finishedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .finishedOnboarding) ?? defaults.finishedOnboarding
        dailyLimitDoubledOn = try container.decodeIfPresent(Date.self, forKey: .dailyLimitDoubledOn)
        dailyLimitDeclinedOn = try container.decodeIfPresent(Date.self, forKey: .dailyLimitDeclinedOn)
        screenshotIncludesZmist = try container.decodeIfPresent(Bool.self, forKey: .screenshotIncludesZmist) ?? defaults.screenshotIncludesZmist
        shareWindowReminderShown = try container.decodeIfPresent(Bool.self, forKey: .shareWindowReminderShown) ?? defaults.shareWindowReminderShown
    }
}

public protocol SettingsStore: Sendable {
    /// Defaults when nothing was saved yet. Unreadable saved settings throw.
    func loadSettings() throws -> AppSettings
    func saveSettings(_ settings: AppSettings) throws
}

/// Keeps settings as one JSON value in `UserDefaults`.
public struct UserDefaultsSettingsStore: SettingsStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "settings"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadSettings() throws -> AppSettings {
        guard let data = defaults.data(forKey: key) else { return AppSettings() }
        return try JSONDecoder().decode(AppSettings.self, from: data)
    }

    public func saveSettings(_ settings: AppSettings) throws {
        defaults.set(try JSONEncoder().encode(settings), forKey: key)
    }
}

public final class InMemorySettingsStore: SettingsStore, @unchecked Sendable {
    private let lock = NSLock()
    private var settings: AppSettings

    public init(_ settings: AppSettings = AppSettings()) {
        self.settings = settings
    }

    public func loadSettings() throws -> AppSettings { lock.withLock { settings } }
    public func saveSettings(_ settings: AppSettings) throws { lock.withLock { self.settings = settings } }
}
