import Foundation

/// One channel's transcription on Soniox, kept alive across dropped
/// connections (1.0 spec §2.3 «Reconnect»).
///
/// ```
///  streaming ──drop / late pong──▶ recovering ──reconnected──▶ streaming
///                                     │  refused, or window over
///                                     └──▶ new Soniox stream, unfinished audio resent
///  finish(): empty frame ──▶ … ──finished response──▶ closed
/// ```
///
/// Soniox's reconnect replays the responses we missed and says which of our
/// messages it got, so nothing is lost or repeated. When it refuses, a new
/// stream gets the audio after the last final word: the open utterance is
/// transcribed again, the final words are not.
actor SonioxSession {
    enum Phase: Equatable {
        case idle, streaming, recovering, closed
    }

    struct Configuration: Sendable {
        let connector: any WebSocketConnector
        let apiKey: String
        let startRequest: String
        let time: any TimeSource
        let endpoint: URL
    }

    private let configuration: Configuration
    private let emit: @Sendable (SpeechEvent) -> Void

    private(set) var phase: Phase = .idle
    private var isFinishing = false
    private var connection: (any WebSocketConnection)?
    private var generation = 0
    private var buffer = SonioxSendBuffer()
    /// The highest buffer number handed to the current connection.
    private var transmittedUpTo = 0
    private var timeline = StreamTimeline()
    private var reconnectToken: String?
    private var reconnectURL: URL?
    private var lastSeq = 0
    private var nextPingId = 1
    private var outstandingPings: [Int: (number: Int, sentAt: Duration)] = [:]
    private var streamOpenedAt: Duration = .zero
    private var finishWaiters: [CheckedContinuation<Void, Never>] = []
    private var pingTask: Task<Void, Never>?
    private var loggedFirstTokens = false
    /// A connection being opened during recovery, not adopted yet. A close
    /// in the meantime must shut it, or it would outlive «Stop».
    private var candidate: (any WebSocketConnection)?
    /// When a new stream's start request went through: Soniox bills from here.
    private var candidateOpenedAt: Duration?

    init(configuration: Configuration, emit: @escaping @Sendable (SpeechEvent) -> Void) {
        self.configuration = configuration
        self.emit = emit
    }

    // MARK: Operations

    /// Opens the first Soniox stream. A failure here is the caller's to show.
    func start() async throws {
        guard phase == .idle else { return }
        try await openNewStream()
        phase = .streaming
        startPinging()
    }

    func send(_ chunk: AudioChunk) async {
        guard phase == .streaming || phase == .recovering, !isFinishing else { return }
        let entry = buffer.appendAudio(chunk)
        timeline.record(streamStart: entry.streamStart, capturedAt: chunk.capturedAt, length: chunk.duration)
        await flushIfStreaming()
    }

    func finalizePending() async {
        guard phase == .streaming || phase == .recovering, !isFinishing else { return }
        guard let text = try? SonioxControl.finalize.encoded() else { return }
        _ = buffer.appendControl(text)
        await flushIfStreaming()
    }

    /// Sends the empty frame that ends the stream and waits for the last words.
    func finish() async {
        switch phase {
        case .closed:
            return
        case .idle:
            phase = .closed
            return
        case .streaming, .recovering:
            break
        }
        // No network or a lost stream: Soniox never answers, and «Stop» would
        // wait forever. After the timeout the stream is closed from our side.
        let time = configuration.time
        let giveUp = Task { [weak self] in
            do {
                try await time.sleep(for: Budgets.sonioxFinishTimeout)
            } catch {
                return
            }
            guard let self else { return }
            await self.cancel()
        }
        if !isFinishing {
            isFinishing = true
            _ = buffer.appendControl("")
            // A send that finds the connection gone recovers in place; on its
            // own task, that recovery cannot hold «Stop» past the timeout.
            Task { await self.flushIfStreaming() }
        }
        guard phase != .closed else {
            giveUp.cancel()
            return
        }
        await withCheckedContinuation { finishWaiters.append($0) }
        giveUp.cancel()
    }

    /// Stops without waiting for the last words.
    func cancel() {
        connection?.abandon()
        close()
    }

    // MARK: Sending

    private func headers() -> [String: String] {
        ["Authorization": "Bearer \(configuration.apiKey)"]
    }

    private func openNewStream() async throws {
        adoptNewStream(try await connectNewStream())
    }

    /// Connects and sends the start request; the caller adopts the connection.
    private func connectNewStream() async throws -> any WebSocketConnection {
        let newConnection = try await configuration.connector.connect(to: configuration.endpoint, headers: headers())
        candidate = newConnection
        do {
            try await newConnection.send(.text(configuration.startRequest))
        } catch {
            dropCandidate()
            throw error
        }
        candidateOpenedAt = configuration.time.now()
        return newConnection
    }

    private func adoptNewStream(_ newConnection: any WebSocketConnection) {
        streamOpenedAt = candidateOpenedAt ?? configuration.time.now()
        candidate = nil
        candidateOpenedAt = nil
        adopt(newConnection, transmittedUpTo: 0)
        DebugLog.write("soniox: stream opened")
    }

    /// Shuts a connection that was not adopted; a stream it opened is billed.
    private func dropCandidate() {
        candidate?.abandon()
        if let opened = candidateOpenedAt {
            emit(.streamClosed(billedDuration: configuration.time.now() - opened))
        }
        candidate = nil
        candidateOpenedAt = nil
    }

    private func adopt(_ newConnection: any WebSocketConnection, transmittedUpTo number: Int) {
        generation += 1
        connection = newConnection
        transmittedUpTo = number
        outstandingPings.removeAll()
        let current = generation
        Task { await self.receive(from: newConnection, generation: current) }
    }

    private func flushIfStreaming() async {
        guard phase == .streaming else { return }
        await flush()
    }

    /// Hands every buffered message the connection has not seen to it, in
    /// order. A message added while this waits is picked up by the loop.
    private func flush() async {
        while let connection, let entry = buffer.entries(after: transmittedUpTo).first {
            transmittedUpTo = entry.number
            let current = generation
            do {
                try await connection.send(entry.message)
            } catch {
                await connectionLost(generation: current)
                return
            }
        }
    }

    // MARK: Receiving

    private func receive(from source: any WebSocketConnection, generation current: Int) async {
        while true {
            let message: WebSocketMessage
            do {
                message = try await source.receive()
            } catch {
                await connectionLost(generation: current)
                return
            }
            guard current == generation, phase != .closed else { return }
            guard case .text(let text) = message else { continue }
            await handle(text)
        }
    }

    private func handle(_ text: String) async {
        let message: SonioxServerMessage
        do {
            message = try SonioxMessageParser.parse(text)
        } catch {
            DebugLog.write("soniox: unreadable message: \(error)")
            emit(.failed(.rejected("Unreadable message from Soniox: \(error)")))
            return
        }
        switch message {
        case .reconnectInfo(let token, let url):
            reconnectToken = token
            reconnectURL = url
        case .reconnected:
            break
        case .pong(let id):
            guard let id, let mark = outstandingPings.removeValue(forKey: id) else { return }
            buffer.confirm(upTo: mark.number)
        case .transcription(let seq, let tokens, let finalAudioMs, let finished):
            if let seq {
                guard seq > lastSeq else { return }
                lastSeq = seq
            }
            buffer.markFinal(upTo: .milliseconds(finalAudioMs))
            if !tokens.isEmpty, !loggedFirstTokens {
                loggedFirstTokens = true
                DebugLog.write("soniox: first words arrived (\(tokens.count) tokens)")
            }
            publish(tokens)
            if finished { close() }
        case .error(let code, let type, let detail):
            DebugLog.write("soniox: error \(code) \(type): \(detail)")
            await handleError(code: code, type: type, detail: detail)
        }
    }

    private func publish(_ tokens: [SonioxToken]) {
        var finals: [SpeechToken] = []
        var provisional: [SpeechToken] = []
        for token in tokens {
            if token.isUtteranceBoundary {
                emit(.tokens(final: finals, provisional: []))
                finals.removeAll()
                emit(.utteranceEnded)
                continue
            }
            let mapped = SpeechToken(
                text: token.text,
                start: timeline.captureTime(at: .milliseconds(token.startMs)),
                end: timeline.captureTime(at: .milliseconds(token.endMs)),
                isFinal: token.isFinal
            )
            if token.isFinal { finals.append(mapped) } else { provisional.append(mapped) }
        }
        emit(.tokens(final: finals, provisional: provisional))
    }

    private func handleError(code: Int, type: String, detail: String) async {
        switch (code, type) {
        case (_, "connection_replaced"):
            return
        case (401, _):
            fail(.invalidKey)
        case (402, _):
            fail(.balanceEmpty)
        case (_, "reconnect_failed"), (408, _), (500..., _):
            // The stream itself is over on Soniox's side: only a new one helps.
            reconnectToken = nil
            await connectionLost(generation: generation)
        default:
            fail(.rejected("\(code) \(type): \(detail)"))
        }
    }

    private func fail(_ error: SpeechError) {
        emit(.failed(error))
        connection?.abandon()
        close()
    }

    private func close() {
        guard phase != .closed else { return }
        phase = .closed
        pingTask?.cancel()
        dropCandidate()
        emit(.streamClosed(billedDuration: configuration.time.now() - streamOpenedAt))
        let waiters = finishWaiters
        finishWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    // MARK: Liveness

    private func startPinging() {
        let time = configuration.time
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await time.sleep(for: Budgets.sonioxPingInterval)
                } catch {
                    return
                }
                guard let self else { return }
                await self.pingOrDetectLoss()
            }
        }
    }

    private func pingOrDetectLoss() async {
        guard phase == .streaming, let connection else { return }
        let now = configuration.time.now()
        if outstandingPings.values.contains(where: { now - $0.sentAt >= Budgets.sonioxPingInterval }) {
            await connectionLost(generation: generation)
            return
        }
        let id = nextPingId
        nextPingId += 1
        outstandingPings[id] = (transmittedUpTo, now)
        guard let text = try? SonioxControl.ping(id: id).encoded() else { return }
        let current = generation
        do {
            try await connection.send(.text(text))
        } catch {
            await connectionLost(generation: current)
        }
    }

    // MARK: Recovery

    private func connectionLost(generation lost: Int) async {
        guard lost == generation, phase == .streaming else { return }
        phase = .recovering
        connection?.abandon()
        connection = nil
        DebugLog.write("soniox: connection lost, recovering")
        emit(.reconnecting)
        await recover()
    }

    private func recover() async {
        let started = configuration.time.now()
        while phase == .recovering {
            let withinWindow = configuration.time.now() - started < Budgets.sonioxReconnectWindow
            if reconnectToken != nil, withinWindow {
                if await attemptReconnect() {
                    await resume()
                    return
                }
                // Refused: the token is gone, go straight to a new stream.
                if reconnectToken == nil { continue }
            } else if await attemptNewStream() {
                await resume()
                return
            }
            if phase == .recovering {
                try? await configuration.time.sleep(for: Budgets.sonioxPingInterval)
            }
        }
    }

    private func resume() async {
        guard phase == .recovering else { return }
        phase = .streaming
        emit(.reconnected)
        await flush()
    }

    /// Soniox's own reconnect: the same stream, missed responses replayed.
    private func attemptReconnect() async -> Bool {
        guard let token = reconnectToken, let url = reconnectURL else { return false }
        let connection: any WebSocketConnection
        do {
            connection = try await configuration.connector.connect(to: url, headers: headers())
            candidate = connection
            try await connection.send(.text(try SonioxControl.reconnect(token: token, lastSeq: lastSeq).encoded()))
        } catch {
            dropCandidate()
            return false
        }
        let reply = await firstMessage(from: connection)
        // Closed while waiting: `close()` has shut the connection already.
        guard phase == .recovering else { return false }
        candidate = nil
        switch reply {
        case .reconnected(let newToken, let lastRequest)?:
            reconnectToken = newToken
            buffer.confirm(upTo: lastRequest)
            reportDroppedAudio()
            adopt(connection, transmittedUpTo: lastRequest)
            return true
        case .error(_, "reconnect_failed", _)?:
            reconnectToken = nil
            connection.abandon()
            return false
        default:
            connection.abandon()
            return false
        }
    }

    /// A fresh Soniox stream, fed the audio of the unfinished utterance.
    private func attemptNewStream() async -> Bool {
        let unfinished = buffer.unfinalizedAudio()
        let oldOpenedAt = streamOpenedAt
        let connection: any WebSocketConnection
        do {
            connection = try await connectNewStream()
        } catch {
            return false
        }
        // Closed while connecting: `close()` shut and billed it, unless the
        // start request went through only after that.
        guard phase == .recovering else {
            dropCandidate()
            return false
        }
        adoptNewStream(connection)
        emit(.streamClosed(billedDuration: streamOpenedAt - oldOpenedAt))
        reportDroppedAudio()
        reconnectToken = nil
        reconnectURL = nil
        lastSeq = 0
        buffer = SonioxSendBuffer()
        reportedDroppedAudio = .zero
        timeline = StreamTimeline()
        for chunk in unfinished {
            let entry = buffer.appendAudio(chunk)
            timeline.record(streamStart: entry.streamStart, capturedAt: chunk.capturedAt, length: chunk.duration)
        }
        if isFinishing { _ = buffer.appendControl("") }
        return true
    }

    private var reportedDroppedAudio: Duration = .zero

    private func reportDroppedAudio() {
        let dropped = buffer.droppedAudio - reportedDroppedAudio
        guard dropped > .zero else { return }
        reportedDroppedAudio = buffer.droppedAudio
        emit(.audioLost(dropped))
    }

    /// The first parsed message on a reconnect connection, or nil after one
    /// ping interval.
    private func firstMessage(from candidate: any WebSocketConnection) async -> SonioxServerMessage? {
        let time = configuration.time
        return await withTaskGroup(of: SonioxServerMessage?.self) { group in
            group.addTask {
                guard case .text(let text)? = try? await candidate.receive() else { return nil }
                return try? SonioxMessageParser.parse(text)
            }
            group.addTask {
                try? await time.sleep(for: Budgets.sonioxPingInterval)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            if first == nil { candidate.abandon() }
            return first
        }
    }
}
