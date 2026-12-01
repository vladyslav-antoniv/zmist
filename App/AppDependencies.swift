import Foundation
import ZmistCore

/// The composition root: the one place that picks real implementations.
@MainActor
enum AppDependencies {
    case ready(ReadyDependencies)
    /// The database could not be opened. The app shows why instead of an empty list.
    case failed(String)

    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "io.github.vladyslav-antoniv.zmist"

    static func live() -> AppDependencies {
        do {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            ).appendingPathComponent("Zmist", isDirectory: true)
            let database = try AppDatabase.onDisk(at: support.appendingPathComponent("zmist.sqlite"))
            return .ready(ReadyDependencies(
                database: database,
                vault: KeychainKeyVault(service: bundleIdentifier),
                keyChecker: ServiceKeyChecker(transport: URLSessionTransport()),
                permissions: SystemPermissionChecker(systemAudioProbe: TCCSystemAudioProbe()),
                settings: UserDefaultsSettingsStore()
            ))
        } catch {
            return .failed(String(describing: error))
        }
    }
}

@MainActor
struct ReadyDependencies {
    let database: AppDatabase
    let vault: any KeyVault
    let keyChecker: any KeyChecker
    let permissions: any PermissionChecker
    let settings: any SettingsStore

    var spaceStore: any SpaceStore { DatabaseSpaceStore(database: database) }

    func makeOnboardingModel() -> OnboardingModel {
        OnboardingModel(permissions: permissions, vault: vault, keyChecker: keyChecker, settings: settings)
    }

    func makeSettingsModel() -> SettingsModel {
        SettingsModel(store: settings, vault: vault, keyChecker: keyChecker)
    }

    func makeSpacesListModel() -> SpacesListModel {
        SpacesListModel(store: spaceStore)
    }
}
