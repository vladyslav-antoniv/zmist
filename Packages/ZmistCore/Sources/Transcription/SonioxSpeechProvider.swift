import Foundation

/// `SpeechProvider` on Soniox `stt-rt-v6`.
public struct SonioxSpeechProvider: SpeechProvider {
    private let vault: any KeyVault
    private let connector: any WebSocketConnector
    private let time: any TimeSource

    public init(vault: any KeyVault, connector: any WebSocketConnector, time: any TimeSource = ContinuousTimeSource()) {
        self.vault = vault
        self.connector = connector
        self.time = time
    }

    public func openStream(channel: Speaker, context: SpeechContext) async throws -> any SpeechStream {
        guard let key = try vault.readSecret(.sonioxAPIKey) else { throw SpeechError.missingKey }
        let request = String(decoding: try JSONEncoder().encode(SonioxStartRequest(context: context)), as: UTF8.self)
        let configuration = SonioxSession.Configuration(
            connector: connector, apiKey: key, startRequest: request, time: time, endpoint: SonioxEndpoints.realtime
        )
        let stream = SonioxSpeechStream(configuration: configuration)
        do {
            try await stream.start()
        } catch let error as SpeechError {
            throw error
        } catch {
            // No network or a refused connection: say it is Soniox, so the
            // chat does not blame the microphone.
            throw SpeechError.serviceUnavailable(String(describing: error))
        }
        return stream
    }
}

/// One channel for the whole call. Soniox caps a stream at 300 minutes, so a
/// new session takes over at a pause after `sonioxStreamRollover`; the old one
/// finishes its last words in the background.
actor SonioxSpeechStream: SpeechStream {
    nonisolated let events: AsyncStream<SpeechEvent>
    private let continuation: AsyncStream<SpeechEvent>.Continuation
    private let configuration: SonioxSession.Configuration
    private var current: SonioxSession
    private var currentStartedAt: Duration = .zero
    private var retiring: [SonioxSession] = []

    init(configuration: SonioxSession.Configuration) {
        let (events, continuation) = AsyncStream<SpeechEvent>.makeStream()
        self.events = events
        self.continuation = continuation
        self.configuration = configuration
        self.current = SonioxSession(configuration: configuration) { continuation.yield($0) }
    }

    func start() async throws {
        try await current.start()
        currentStartedAt = configuration.time.now()
    }

    func send(_ chunk: AudioChunk) async {
        if age >= Budgets.sonioxStreamForcedRollover { await rollOver() }
        await current.send(chunk)
    }

    /// The gate just closed: a pause, the right moment to roll over.
    func finalizePending() async {
        await current.finalizePending()
        if age >= Budgets.sonioxStreamRollover { await rollOver() }
    }

    func finish() async {
        await current.finish()
        for session in retiring { await session.finish() }
        retiring.removeAll()
        continuation.finish()
    }

    private var age: Duration { configuration.time.now() - currentStartedAt }

    private func rollOver() async {
        let next = SonioxSession(configuration: configuration) { [continuation] in continuation.yield($0) }
        do {
            try await next.start()
        } catch {
            return
        }
        let old = current
        current = next
        currentStartedAt = configuration.time.now()
        retiring.append(old)
        Task { await old.finish() }
    }
}
