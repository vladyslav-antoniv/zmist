import Foundation
import Testing
@testable import ZmistCore

struct SonioxSessionTests {
    private let endpoint = URL(string: "wss://stt-rt.soniox.com/transcribe-websocket")!
    private let reconnectURL = "wss://stt-rt.soniox.com/transcribe-websocket?reconnect=true&r=abc"

    private func makeSession(_ connector: FakeWebSocketConnector, time: ManualTimeSource = ManualTimeSource()) -> (SonioxSession, EventLog<SpeechEvent>) {
        let log = EventLog<SpeechEvent>()
        let session = SonioxSession(
            configuration: .init(connector: connector, apiKey: "soniox-key", startRequest: "{start}", time: time, endpoint: endpoint),
            emit: { log.append($0) }
        )
        return (session, log)
    }

    private func chunk(ms: Int, at capture: Int, value: Int16) -> AudioChunk {
        AudioChunk(channel: .them, samples: [Int16](repeating: value, count: ms * 16), capturedAt: .milliseconds(capture))
    }

    private func finalWords(_ log: EventLog<SpeechEvent>) -> [String] {
        log.all.flatMap { event -> [String] in
            if case .tokens(let finals, _) = event { return finals.map(\.text) }
            return []
        }
    }

    @Test func theKeyGoesInTheHeaderAndTheStartRequestFirst() async throws {
        let connector = FakeWebSocketConnector()
        let (session, _) = makeSession(connector)
        try await session.start()
        let first = try #require(connector.connections.first)
        #expect(first.headers["Authorization"] == "Bearer soniox-key")
        #expect(first.sentTexts.first == "{start}")
    }

    @Test func aDropMidUtteranceReconnectsResendsAndCompletesTheUtteranceOnce() async throws {
        let connector = FakeWebSocketConnector()
        connector.configure = { connection, index in
            guard index == 1 else { return }
            connection.onSend = { message, socket in
                guard case .text(let text) = message, text.contains("\"reconnect\"") else { return }
                socket.push(#"{"type":"reconnected","reconnect_token":"t2","last_request":1}"#)
                socket.push(#"{"tokens":[{"text":" протягне","start_ms":150,"end_ms":190,"is_final":true},{"text":"<end>","is_final":true}],"final_audio_proc_ms":200,"seq":2}"#)
                socket.push(#"{"tokens":[{"text":"Скільки","start_ms":0,"end_ms":60,"is_final":true}],"final_audio_proc_ms":60,"seq":1}"#)
            }
        }
        let (session, log) = makeSession(connector)
        try await session.start()
        let first = connector.connections[0]
        first.push(#"{"type":"reconnect","reconnect_token":"t1","reconnect_url":"\#(reconnectURL)"}"#)
        await session.send(chunk(ms: 100, at: 10_000, value: 1))
        await session.send(chunk(ms: 100, at: 10_100, value: 2))
        first.push(#"{"tokens":[{"text":"Скільки","start_ms":0,"end_ms":60,"is_final":true},{"text":" він","start_ms":70,"end_ms":120,"is_final":false}],"final_audio_proc_ms":60,"seq":1}"#)
        await waitUntil { finalWords(log) == ["Скільки"] }

        first.drop()
        await waitUntil { log.all.contains(.utteranceEnded) }

        #expect(finalWords(log) == ["Скільки", " протягне"])
        #expect(log.all.filter { $0 == .utteranceEnded }.count == 1)
        #expect(log.all.contains(.reconnecting))
        #expect(log.all.contains(.reconnected))
        let second = connector.connections[1]
        #expect(second.url.absoluteString == reconnectURL)
        let reconnect = try #require(second.sentTexts.first)
        #expect(reconnect.contains("\"last_seq\":1"))
        #expect(reconnect.contains("\"reconnect_token\":\"t1\""))
        // Only message 2 is resent: the server reported it got message 1.
        await waitUntil { second.sentAudio.count == 1 }
        #expect(second.sentAudio == [SonioxSendBuffer.pcm([Int16](repeating: 2, count: 1_600))])
    }

    @Test func aRefusedReconnectStartsANewStreamWithTheAudioAfterTheLastFinalWord() async throws {
        let connector = FakeWebSocketConnector()
        connector.configure = { connection, index in
            guard index == 1 else { return }
            connection.onSend = { message, socket in
                guard case .text(let text) = message, text.contains("\"reconnect\"") else { return }
                socket.push(#"{"tokens":[],"error_code":400,"error_type":"reconnect_failed","error_message":"Start a new stream."}"#)
            }
        }
        let (session, log) = makeSession(connector)
        try await session.start()
        let first = connector.connections[0]
        first.push(#"{"type":"reconnect","reconnect_token":"t1","reconnect_url":"\#(reconnectURL)"}"#)
        await session.send(chunk(ms: 100, at: 0, value: 1))
        await session.send(chunk(ms: 100, at: 100, value: 2))
        first.push(#"{"tokens":[{"text":"Так","start_ms":0,"end_ms":90,"is_final":true},{"text":" ні","start_ms":120,"end_ms":180,"is_final":false}],"final_audio_proc_ms":100,"seq":1}"#)
        await waitUntil { finalWords(log) == ["Так"] }

        first.drop()
        await waitUntil { connector.connections.count == 3 && connector.connections[2].sentAudio.count == 1 }

        let third = connector.connections[2]
        #expect(third.url == endpoint)
        #expect(third.sentTexts.first == "{start}")
        #expect(third.sentAudio == [SonioxSendBuffer.pcm([Int16](repeating: 2, count: 1_600))])
        #expect(log.all.contains { if case .streamClosed = $0 { return true } else { return false } })

        third.push(#"{"tokens":[{"text":"ні","start_ms":20,"end_ms":80,"is_final":true}],"final_audio_proc_ms":100}"#)
        await waitUntil { finalWords(log).count == 2 }
        #expect(finalWords(log) == ["Так", "ні"])
        // The new stream's word maps back to its original capture time.
        let lastTokens = log.all.compactMap { event -> [SpeechToken]? in
            if case .tokens(let finals, _) = event, !finals.isEmpty { return finals } else { return nil }
        }.last
        #expect(lastTokens?.first?.start == .milliseconds(120))
    }

    @Test func anInvalidKeyFailsWithoutReconnecting() async throws {
        let connector = FakeWebSocketConnector()
        let (session, log) = makeSession(connector)
        try await session.start()
        connector.connections[0].push(#"{"tokens":[],"error_code":401,"error_type":"unauthenticated","error_message":"Incorrect API key"}"#)
        await waitUntil { log.all.contains(.failed(.invalidKey)) }
        #expect(connector.connections.count == 1)
        #expect(await session.phase == .closed)
    }

    @Test func anEmptyBalanceFailsWithoutReconnecting() async throws {
        let connector = FakeWebSocketConnector()
        let (session, log) = makeSession(connector)
        try await session.start()
        connector.connections[0].push(#"{"tokens":[],"error_code":402,"error_type":"organization_balance_exhausted","error_message":"x"}"#)
        await waitUntil { log.all.contains(.failed(.balanceEmpty)) }
        #expect(connector.connections.count == 1)
    }

    @Test func connectionReplacedIsNotShownAsAnError() async throws {
        let connector = FakeWebSocketConnector()
        let (session, log) = makeSession(connector)
        try await session.start()
        connector.connections[0].push(#"{"tokens":[],"error_code":400,"error_type":"connection_replaced","error_message":"x"}"#)
        connector.connections[0].push(#"{"tokens":[{"text":"ok","start_ms":0,"end_ms":10,"is_final":true}],"final_audio_proc_ms":10}"#)
        await waitUntil { finalWords(log) == ["ok"] }
        #expect(!log.all.contains { if case .failed = $0 { return true } else { return false } })
    }

    @Test func aMissingPongCountsAsALostConnection() async throws {
        let connector = FakeWebSocketConnector()
        let time = ManualTimeSource()
        let (session, log) = makeSession(connector, time: time)
        try await session.start()
        await waitUntil { time.sleeperCount == 1 }
        time.advance(by: Budgets.sonioxPingInterval)
        await waitUntil { connector.connections[0].sentTexts.contains { $0.contains("\"ping\"") } }
        await waitUntil { time.sleeperCount == 1 }
        time.advance(by: Budgets.sonioxPingInterval)
        await waitUntil { log.all.contains(.reconnecting) }
        #expect(connector.connections[0].closed)
    }

    @Test func aStreamIsBilledForTheWholeTimeItWasOpenSilenceIncluded() async throws {
        let connector = FakeWebSocketConnector()
        connector.configure = { connection, _ in
            connection.onSend = { message, socket in
                if message == .text("") { socket.push(#"{"tokens":[],"final_audio_proc_ms":1000,"finished":true}"#) }
            }
        }
        let time = ManualTimeSource()
        let (session, log) = makeSession(connector, time: time)
        try await session.start()
        await session.send(chunk(ms: 1_000, at: 0, value: 1))
        time.advance(by: .seconds(600))
        await session.finish()
        let billed = log.all.compactMap { event -> Duration? in
            if case .streamClosed(let billed) = event { return billed }
            return nil
        }
        #expect(billed == [.seconds(600)])
    }

    @Test func finishSendsTheEmptyFrameAndWaitsForTheFinishedResponse() async throws {
        let connector = FakeWebSocketConnector()
        connector.configure = { connection, _ in
            connection.onSend = { message, socket in
                if message == .text("") {
                    socket.push(#"{"tokens":[{"text":"кінець","start_ms":0,"end_ms":10,"is_final":true}],"final_audio_proc_ms":10,"finished":true}"#)
                }
            }
        }
        let (session, log) = makeSession(connector)
        try await session.start()
        await session.finish()
        #expect(finalWords(log) == ["кінець"])
        #expect(log.all.contains { if case .streamClosed = $0 { return true } else { return false } })
        #expect(await session.phase == .closed)
    }
    private func billed(_ log: EventLog<SpeechEvent>) -> [Duration] {
        log.all.compactMap { event -> Duration? in
            if case .streamClosed(let billed) = event { return billed }
            return nil
        }
    }

    @Test func finishGivesUpWhenSonioxNeverAnswers() async throws {
        let connector = FakeWebSocketConnector()
        let time = ManualTimeSource()
        let (session, log) = makeSession(connector, time: time)
        try await session.start()
        await waitUntil { time.sleeperCount == 1 }
        let finishing = Task { await session.finish() }
        await waitUntil { time.sleeperCount == 2 }
        try #require(time.sleeperCount == 2, "the timeout waits on the session's clock")
        time.advance(by: Budgets.sonioxFinishTimeout)
        await finishing.value
        #expect(await session.phase == .closed)
        #expect(connector.connections[0].closed)
        #expect(billed(log) == [Budgets.sonioxFinishTimeout])
    }

    @Test func finishGivesUpWhenItsLastFrameFindsTheConnectionGone() async throws {
        let connector = FakeWebSocketConnector()
        let time = ManualTimeSource()
        let (session, log) = makeSession(connector, time: time)
        try await session.start()
        await waitUntil { time.sleeperCount == 1 }
        connector.connections[0].failSends()
        let network = ManualTimeSource()
        connector.beforeConnect = { try? await network.sleep(for: .seconds(60)) }
        let finished = EventLog<Bool>()
        Task {
            await session.finish()
            finished.append(true)
        }
        // The ping and the finish timeout; the recovery waits for a network that does not answer.
        await waitUntil { time.sleeperCount == 2 && network.sleeperCount == 1 }
        try #require(time.sleeperCount == 2, "the timeout runs while the recovery waits")
        time.advance(by: Budgets.sonioxFinishTimeout)
        await waitUntil { !finished.all.isEmpty }
        #expect(finished.all == [true])
        #expect(await session.phase == .closed)
        #expect(billed(log) == [Budgets.sonioxFinishTimeout])
        network.advance(by: .seconds(60))
    }

    @Test func aStreamThatConnectsAfterTheCloseIsShutAndNeverResumes() async throws {
        let connector = FakeWebSocketConnector()
        let time = ManualTimeSource()
        let network = ManualTimeSource()
        let (session, log) = makeSession(connector, time: time)
        try await session.start()
        await session.send(chunk(ms: 100, at: 0, value: 1))
        connector.beforeConnect = { try? await network.sleep(for: .seconds(1)) }
        connector.connections[0].drop()
        await waitUntil { network.sleeperCount == 1 }
        let finishing = Task { await session.finish() }
        await waitUntil { time.sleeperCount == 2 }
        try #require(time.sleeperCount == 2, "the timeout waits on the session's clock")
        time.advance(by: Budgets.sonioxFinishTimeout)
        await finishing.value
        #expect(await session.phase == .closed)

        network.advance(by: .seconds(1))
        await waitUntil { connector.connections.count == 2 && connector.connections[1].closed }
        #expect(connector.connections[1].closed)
        #expect(await session.phase == .closed)
        #expect(!log.all.contains(.reconnected))
        #expect(billed(log) == [Budgets.sonioxFinishTimeout, .zero])
    }
}

