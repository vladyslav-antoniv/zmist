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
            let vault = KeychainKeyVault(service: bundleIdentifier)
            return .ready(ReadyDependencies(
                database: database,
                vault: vault,
                recording: makeRecordingController(database: database, vault: vault, answers: makeAnswers(database: database, vault: vault)),
                keyChecker: ServiceKeyChecker(transport: URLSessionTransport()),
                permissions: SystemPermissionChecker(systemAudioProbe: TCCSystemAudioProbe()),
                settings: UserDefaultsSettingsStore()
            ))
        } catch {
            return .failed(String(describing: error))
        }
    }

    /// `-ZmistDemoSpeech YES` on launch replays a written conversation instead
    /// of using the microphone, the call apps and Soniox.
    static var usesDemoSpeech: Bool { UserDefaults.standard.bool(forKey: "ZmistDemoSpeech") }

    private static func makeAnswers(database: AppDatabase, vault: any KeyVault) -> AnswerEnvironment {
        AnswerEnvironment(
            provider: ClaudeClient(vault: vault, transport: URLSessionTransport()),
            usage: DatabaseUsageRecorder(database: database), ledger: DatabaseCostLedger(database: database),
            settings: UserDefaultsSettingsStore(), conversations: DatabaseConversationStore(database: database), database: database
        )
    }

    private static func makeRecordingController(database: AppDatabase, vault: any KeyVault, answers: AnswerEnvironment) -> RecordingController {
        RecordingController(conversations: DatabaseConversationStore(database: database), answers: answers) {
            let utterances = DatabaseUtteranceStore(database: database)
            let usage = DatabaseUsageRecorder(database: database)
            if usesDemoSpeech {
                return RecordingSession.Dependencies(
                    sources: [SilentAudioSource(channel: .them), SilentAudioSource(channel: .me)],
                    speech: ScriptedSpeechProvider(lines: DemoConversation.lines),
                    utterances: utterances, usage: usage
                )
            }
            let clock = RecordingClock()
            return RecordingSession.Dependencies(
                sources: [CallAudioSource(clock: clock), MicrophoneSource(clock: clock)],
                speech: SonioxSpeechProvider(vault: vault, connector: URLSessionWebSocketConnector()),
                utterances: utterances, usage: usage
            )
        }
    }
}

@MainActor
struct ReadyDependencies {
    let database: AppDatabase
    let vault: any KeyVault
    let recording: RecordingController
    let keyChecker: any KeyChecker
    let permissions: any PermissionChecker
    let settings: any SettingsStore

    var spaceStore: any SpaceStore { DatabaseSpaceStore(database: database) }
    var conversationStore: any ConversationStore { DatabaseConversationStore(database: database) }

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
