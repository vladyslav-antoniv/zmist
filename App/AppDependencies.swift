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
        DebugLog.trimAtLaunch()
        do {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            ).appendingPathComponent("Zmist", isDirectory: true)
            let database = try AppDatabase.onDisk(at: support.appendingPathComponent("zmist.sqlite"))
            let vault = KeychainKeyVault(service: bundleIdentifier)
            let folders = MaterialFolders(root: support)
            let client = ClaudeClient(vault: vault, transport: URLSessionTransport())
            let usage = DatabaseUsageRecorder(database: database)
            let preparation = HaikuPreparation(provider: client, usage: usage)
            let pipeline = IngestionPipeline(dependencies: .init(
                database: database, folders: folders, describer: preparation, mapWriter: preparation,
                counter: client, embedder: HashingEmbedder(), approval: AlertPreparationApproval()
            ))
            let materials = MaterialAnswers(database: database, folders: folders, embedder: HashingEmbedder(), provider: client)
            Task { try? await pipeline.resumeUnfinished() }
            let settings = UserDefaultsSettingsStore()
            let recording = makeRecordingController(
                database: database, vault: vault, answers: makeAnswers(database: database, client: client, materials: materials, vault: vault), pipeline: pipeline
            )
            let screenshots = ScreenshotController(recording: recording, screenshotter: ScreenCaptureKitScreenshotter(), folders: folders, settings: settings)
            return .ready(ReadyDependencies(
                database: database,
                vault: vault,
                recording: recording,
                screenshots: screenshots,
                hotkeys: HotkeyRegistrar(recording: recording, screenshots: screenshots),
                folders: folders,
                materials: MaterialServices(pipeline: pipeline, repository: MaterialRepository(database: database),
                                            sources: SourceDirectory(database: database, folders: folders), database: database, folders: folders),
                keyChecker: ServiceKeyChecker(transport: URLSessionTransport()),
                permissions: SystemPermissionChecker(systemAudioProbe: TCCSystemAudioProbe()),
                settings: settings
            ))
        } catch {
            return .failed(String(describing: error))
        }
    }

    /// `-ZmistDemoSpeech YES` on launch replays a written conversation instead
    /// of using the microphone, the call apps and Soniox.
    static var usesDemoSpeech: Bool { UserDefaults.standard.bool(forKey: "ZmistDemoSpeech") }

    private static func makeAnswers(database: AppDatabase, client: ClaudeClient, materials: MaterialAnswers, vault: any KeyVault) -> AnswerEnvironment {
        AnswerEnvironment(
            provider: client,
            usage: DatabaseUsageRecorder(database: database), ledger: DatabaseCostLedger(database: database),
            settings: UserDefaultsSettingsStore(), conversations: DatabaseConversationStore(database: database), database: database,
            context: { space, conversationId in try await materials.context(space: space, conversationId: conversationId) },
            materials: materials, workTools: KeychainWorkTools(vault: vault)
        )
    }

    private static func makeRecordingController(
        database: AppDatabase, vault: any KeyVault, answers: AnswerEnvironment, pipeline: IngestionPipeline
    ) -> RecordingController {
        RecordingController(conversations: DatabaseConversationStore(database: database), answers: answers, materials: pipeline) {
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
                // The microphone first: if voice processing is ever on again, it
                // rearranges the audio devices, and the tap must be built after that.
                sources: [MicrophoneSource(clock: clock), CallAudioSource(clock: clock)],
                speech: SonioxSpeechProvider(vault: vault, connector: URLSessionWebSocketConnector()),
                utterances: utterances, usage: usage, suppressesEcho: AudioOutput.isLoudspeaker
            )
        }
    }
}

@MainActor
struct ReadyDependencies {
    let database: AppDatabase
    let vault: any KeyVault
    let recording: RecordingController
    let screenshots: ScreenshotController
    let hotkeys: HotkeyRegistrar
    let folders: MaterialFolders
    let materials: MaterialServices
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

    func makeHistory() -> ConversationHistory {
        ConversationHistory(database: database, folders: folders, materials: materials.pipeline)
    }

    func makeSpacesListModel() -> SpacesListModel {
        SpacesListModel(store: spaceStore)
    }
}
