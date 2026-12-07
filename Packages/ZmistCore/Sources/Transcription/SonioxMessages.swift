import Foundation

/// The start request of a Soniox real-time stream. The API key travels in
/// the connection's `Authorization` header, never in this body.
struct SonioxStartRequest: Encodable, Equatable {
    struct Context: Encodable, Equatable {
        struct Entry: Encodable, Equatable {
            let key: String
            let value: String
        }

        let general: [Entry]?
        let text: String?
        let terms: [String]?
    }

    let model: String
    let audioFormat = "pcm_s16le"
    let sampleRate = Budgets.audioSampleRate
    let numChannels = 1
    let languageHints: [String]
    let context: Context?
    let enableEndpointDetection = true
    let enableReconnect = true

    enum CodingKeys: String, CodingKey {
        case model
        case audioFormat = "audio_format"
        case sampleRate = "sample_rate"
        case numChannels = "num_channels"
        case languageHints = "language_hints"
        case context
        case enableEndpointDetection = "enable_endpoint_detection"
        case enableReconnect = "enable_reconnect"
    }

    /// Zmist users speak Ukrainian and English, often mixed.
    static let languageHints = ["uk", "en"]

    init(model: String = SonioxEndpoints.realtimeModel, context: SpeechContext) {
        self.model = model
        self.languageHints = Self.languageHints
        self.context = Self.trimmedContext(context)
    }

    /// Fits the context under `Budgets.sonioxContextMaxCharacters`: the topic
    /// first, then terms in the order given, then as much description as fits.
    static func trimmedContext(_ context: SpeechContext) -> Context? {
        var left = Budgets.sonioxContextMaxCharacters
        let topic = String(context.topic.prefix(left))
        left -= topic.count
        var terms: [String] = []
        for term in context.terms where !term.isEmpty && term.count <= left {
            terms.append(term)
            left -= term.count
        }
        let text = String(context.description.prefix(left))
        let general = topic.isEmpty ? nil : [Context.Entry(key: "topic", value: topic)]
        guard general != nil || !terms.isEmpty || !text.isEmpty else { return nil }
        return Context(general: general, text: text.isEmpty ? nil : text, terms: terms.isEmpty ? nil : terms)
    }
}

/// Messages Zmist sends besides audio.
enum SonioxControl: Equatable {
    case ping(id: Int)
    case finalize
    case reconnect(token: String, lastSeq: Int)

    private struct Body: Encodable {
        let type: String
        let id: Int?
        let reconnect_token: String?
        let last_seq: Int?
    }

    func encoded() throws -> String {
        let body: Body
        switch self {
        case .ping(let id): body = Body(type: "ping", id: id, reconnect_token: nil, last_seq: nil)
        case .finalize: body = Body(type: "finalize", id: nil, reconnect_token: nil, last_seq: nil)
        case .reconnect(let token, let lastSeq):
            body = Body(type: "reconnect", id: nil, reconnect_token: token, last_seq: lastSeq)
        }
        return String(decoding: try JSONEncoder().encode(body), as: UTF8.self)
    }
}

struct SonioxToken: Equatable {
    let text: String
    let startMs: Int
    let endMs: Int
    let isFinal: Bool

    /// `<end>` — endpoint detected; `<fin>` — a `finalize` was honored.
    var isUtteranceBoundary: Bool { text == "<end>" || text == "<fin>" }
}

enum SonioxServerMessage: Equatable {
    case reconnectInfo(token: String, url: URL)
    case reconnected(token: String, lastRequest: Int)
    case pong(id: Int?)
    case transcription(seq: Int?, tokens: [SonioxToken], finalAudioMs: Int, finished: Bool)
    case error(code: Int, type: String, message: String)
}

enum SonioxParseError: Error, Equatable {
    case notJSON
    case unrecognized(String)
}

enum SonioxMessageParser {
    private struct Raw: Decodable {
        struct Token: Decodable {
            let text: String
            let start_ms: Int?
            let end_ms: Int?
            let is_final: Bool?
        }

        let type: String?
        let id: Int?
        let reconnect_token: String?
        let reconnect_url: String?
        let last_request: Int?
        let tokens: [Token]?
        let seq: Int?
        let final_audio_proc_ms: Int?
        let finished: Bool?
        let error_code: Int?
        let error_type: String?
        let error_message: String?
    }

    static func parse(_ text: String) throws -> SonioxServerMessage {
        let raw: Raw
        do {
            raw = try JSONDecoder().decode(Raw.self, from: Data(text.utf8))
        } catch {
            throw SonioxParseError.notJSON
        }
        if let code = raw.error_code {
            return .error(code: code, type: raw.error_type ?? "", message: raw.error_message ?? "")
        }
        switch raw.type {
        case "reconnect":
            guard let token = raw.reconnect_token, let urlText = raw.reconnect_url, let url = URL(string: urlText) else {
                throw SonioxParseError.unrecognized("reconnect without token or url")
            }
            return .reconnectInfo(token: token, url: url)
        case "reconnected":
            guard let token = raw.reconnect_token, let lastRequest = raw.last_request else {
                throw SonioxParseError.unrecognized("reconnected without token or last_request")
            }
            return .reconnected(token: token, lastRequest: lastRequest)
        case "pong":
            return .pong(id: raw.id)
        case nil:
            guard let tokens = raw.tokens else { throw SonioxParseError.unrecognized("no tokens, no type") }
            let parsed = tokens.map { token in
                SonioxToken(
                    text: token.text, startMs: token.start_ms ?? 0, endMs: token.end_ms ?? 0,
                    isFinal: token.is_final ?? false
                )
            }
            return .transcription(
                seq: raw.seq, tokens: parsed, finalAudioMs: raw.final_audio_proc_ms ?? 0,
                finished: raw.finished ?? false
            )
        case .some(let type):
            throw SonioxParseError.unrecognized("type \(type)")
        }
    }
}
