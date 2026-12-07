import Foundation
import Testing
@testable import ZmistCore

struct SonioxSpeechStreamTests {
    @Test func aMissingKeyIsAnErrorBeforeAnyConnection() async {
        let connector = FakeWebSocketConnector()
        let provider = SonioxSpeechProvider(vault: InMemoryKeyVault(), connector: connector, time: ManualTimeSource())
        await #expect(throws: SpeechError.missingKey) {
            _ = try await provider.openStream(channel: .them, context: SpeechContext())
        }
        #expect(connector.connections.isEmpty)
    }

    @Test func rolloverAtAPauseKeepsEveryWordOnce() async throws {
        let connector = FakeWebSocketConnector()
        connector.configure = { connection, index in
            connection.onSend = { message, socket in
                guard message == .text("") else { return }
                let word = index == 0 ? "до" : "після"
                socket.push(#"{"tokens":[{"text":"\#(word)","start_ms":0,"end_ms":10,"is_final":true}],"final_audio_proc_ms":10,"finished":true}"#)
            }
        }
        let time = ManualTimeSource()
        let provider = SonioxSpeechProvider(vault: InMemoryKeyVault(secrets: [.sonioxAPIKey: "k"]), connector: connector, time: time)
        let stream = try await provider.openStream(channel: .them, context: SpeechContext(terms: ["STM32"]))
        let log = EventLog<SpeechEvent>()
        let reader = Task { for await event in stream.events { log.append(event) } }

        let start = try #require(connector.connections.first?.sentTexts.first)
        #expect(start.contains("STM32"))
        #expect(!start.contains("\"k\""))

        await stream.send(AudioChunk(channel: .them, samples: [1, 2], capturedAt: .zero))
        time.advance(by: Budgets.sonioxStreamRollover)
        await stream.finalizePending()
        #expect(connector.connections.count == 2)

        await stream.finish()
        await reader.value
        let words = log.all.flatMap { event -> [String] in
            if case .tokens(let finals, _) = event { return finals.map(\.text) } else { return [] }
        }
        #expect(words.sorted() == ["до", "після"])
        let closed = log.all.filter { if case .streamClosed = $0 { return true } else { return false } }
        #expect(closed.count == 2)
    }

    @Test func noRolloverBeforeTheLimit() async throws {
        let connector = FakeWebSocketConnector()
        let time = ManualTimeSource()
        let provider = SonioxSpeechProvider(vault: InMemoryKeyVault(secrets: [.sonioxAPIKey: "k"]), connector: connector, time: time)
        let stream = try await provider.openStream(channel: .me, context: SpeechContext())
        time.advance(by: Budgets.sonioxStreamRollover - .seconds(1))
        await stream.finalizePending()
        #expect(connector.connections.count == 1)
    }
}
