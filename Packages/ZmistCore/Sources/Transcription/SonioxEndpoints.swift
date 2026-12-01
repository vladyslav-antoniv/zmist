import Foundation

enum SonioxEndpoints {
    static let models = URL(literal: "https://api.soniox.com/v1/models")
    static let realtime = URL(literal: "wss://stt-rt.soniox.com/transcribe-websocket")
    static let realtimeModel = "stt-rt-v6"
}
