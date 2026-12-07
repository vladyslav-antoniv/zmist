import Foundation
import Testing
@testable import ZmistCore

struct SonioxMessagesTests {
    private func json(_ request: SonioxStartRequest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(request)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func startRequestDescribesOurAudioAndTurnsReconnectOn() throws {
        let body = try json(SonioxStartRequest(context: SpeechContext(terms: ["STM32"])))
        #expect(body["model"] as? String == "stt-rt-v6")
        #expect(body["audio_format"] as? String == "pcm_s16le")
        #expect(body["sample_rate"] as? Int == 16_000)
        #expect(body["num_channels"] as? Int == 1)
        #expect(body["enable_reconnect"] as? Bool == true)
        #expect(body["enable_endpoint_detection"] as? Bool == true)
        #expect(body["api_key"] == nil)
    }

    @Test func contextIsCutToTheLimitTopicAndTermsFirst() {
        let longDescription = String(repeating: "опис ", count: 5_000)
        let context = SonioxStartRequest.trimmedContext(
            SpeechContext(terms: ["STM32", "ESP32", "BME280"], topic: "Захист курсового", description: longDescription)
        )
        let total = (context?.general?.first?.value.count ?? 0)
            + (context?.terms?.reduce(0) { $0 + $1.count } ?? 0)
            + (context?.text?.count ?? 0)
        #expect(total == Budgets.sonioxContextMaxCharacters)
        #expect(context?.terms == ["STM32", "ESP32", "BME280"])
        #expect(context?.general?.first?.value == "Захист курсового")
    }

    @Test func pingAndFinalizeCarryOnlyWhatSonioxExpects() throws {
        let ping = try JSONSerialization.jsonObject(with: Data(try SonioxControl.ping(id: 7).encoded().utf8)) as? [String: Any]
        #expect(ping?.count == 2)
        #expect(ping?["id"] as? Int == 7)
        #expect(try SonioxControl.finalize.encoded() == #"{"type":"finalize"}"#)
    }

    @Test func anEmptyContextIsLeftOut() {
        #expect(SonioxStartRequest.trimmedContext(SpeechContext()) == nil)
    }

    @Test func reconnectTokenIsQuotedSafely() throws {
        let message = try SonioxControl.reconnect(token: #"a"b\c"#, lastSeq: 3).encoded()
        let decoded = try JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any]
        #expect(decoded?["reconnect_token"] as? String == #"a"b\c"#)
        #expect(decoded?["last_seq"] as? Int == 3)
    }

    @Test func transcriptionResponseCarriesTokensSeqAndBoundaries() throws {
        let message = try SonioxMessageParser.parse("""
        {"tokens":[{"text":"Hello","start_ms":600,"end_ms":760,"confidence":0.97,"is_final":true},
        {"text":"<end>","is_final":true}],"final_audio_proc_ms":760,"total_audio_proc_ms":880,"seq":4}
        """)
        guard case .transcription(let seq, let tokens, let finalMs, let finished) = message else {
            Issue.record("expected transcription, got \(message)")
            return
        }
        #expect(seq == 4)
        #expect(finalMs == 760)
        #expect(!finished)
        #expect(tokens.map(\.text) == ["Hello", "<end>"])
        #expect(tokens[1].isUtteranceBoundary)
    }

    @Test func finishedResponseIsRecognized() throws {
        let message = try SonioxMessageParser.parse(#"{"tokens":[],"final_audio_proc_ms":1560,"total_audio_proc_ms":1680,"finished":true}"#)
        #expect(message == .transcription(seq: nil, tokens: [], finalAudioMs: 1_560, finished: true))
    }

    @Test func errorResponseIsAnErrorNotAnEmptyTranscription() throws {
        let message = try SonioxMessageParser.parse("""
        {"tokens":[],"error_code":402,"error_type":"organization_balance_exhausted","error_message":"Organization balance exhausted."}
        """)
        #expect(message == .error(code: 402, type: "organization_balance_exhausted", message: "Organization balance exhausted."))
    }

    @Test func reconnectAndReconnectedAndPongAreParsed() throws {
        #expect(try SonioxMessageParser.parse(#"{"type":"reconnect","reconnect_token":"t1","reconnect_url":"wss://x/y?r=1"}"#)
            == .reconnectInfo(token: "t1", url: URL(string: "wss://x/y?r=1")!))
        #expect(try SonioxMessageParser.parse(#"{"type":"reconnected","reconnect_token":"t2","last_request":118}"#)
            == .reconnected(token: "t2", lastRequest: 118))
        #expect(try SonioxMessageParser.parse(#"{"type":"pong","id":7}"#) == .pong(id: 7))
    }

    @Test func anUnknownMessageIsAnErrorNotSilence() {
        #expect(throws: SonioxParseError.unrecognized("type surprise")) {
            try SonioxMessageParser.parse(#"{"type":"surprise"}"#)
        }
        #expect(throws: SonioxParseError.notJSON) { try SonioxMessageParser.parse("not json") }
    }
}
