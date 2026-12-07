import Foundation

public enum WebSocketMessage: Sendable, Equatable {
    case text(String)
    case binary(Data)
}

public enum WebSocketError: Error, Equatable, Sendable {
    case closed(code: Int)
    case failed(String)
}

/// One open WebSocket. The app uses `URLSessionWebSocketTask`; tests a fake.
public protocol WebSocketConnection: Sendable {
    func send(_ message: WebSocketMessage) async throws
    /// The next message; throws when the connection closes or fails.
    func receive() async throws -> WebSocketMessage
    /// Closes without telling the server the stream is over (not 1000).
    func abandon()
}

public protocol WebSocketConnector: Sendable {
    func connect(to url: URL, headers: [String: String]) async throws -> any WebSocketConnection
}
