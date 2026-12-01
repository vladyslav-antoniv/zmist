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

    public init(
        hotkeyHands: HotkeyHands = .both,
        dailyLimit: Money = Budgets.defaultDailyLimit,
        jsonExportFormat: JSONExportFormat = .simple,
        keepsHistory: Bool = true,
        finishedOnboarding: Bool = false
    ) {
        self.hotkeyHands = hotkeyHands
        self.dailyLimit = dailyLimit
        self.jsonExportFormat = jsonExportFormat
        self.keepsHistory = keepsHistory
        self.finishedOnboarding = finishedOnboarding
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
