import Foundation

/// The result of the "Check" button next to a key (screen 1, screen 17).
public enum KeyCheckResult: Equatable, Sendable {
    case works
    /// The service answered and refused the key.
    case invalid
    /// No answer, or an answer that says nothing about the key. Not a verdict.
    case couldNotCheck(String)
}

/// Asks a service whether a key is accepted, with a free request.
public protocol KeyChecker: Sendable {
    func checkKey(_ key: String, for kind: SecretKind) async -> KeyCheckResult
}

/// Checks keys against `GET /v1/models` of Anthropic and Soniox. Listing
/// models is free on both and needs a valid key.
public struct ServiceKeyChecker: KeyChecker {
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    public func checkKey(_ key: String, for kind: SecretKind) async -> KeyCheckResult {
        guard let request = Self.checkRequest(key: key, for: kind) else {
            return .couldNotCheck(String(localized: "Zmist does not call this service itself; Claude uses the token."))
        }
        do {
            let (_, response) = try await transport.send(request)
            switch response.statusCode {
            case 200: return .works
            case 401, 403: return .invalid
            default: return .couldNotCheck("HTTP \(response.statusCode)")
            }
        } catch {
            return .couldNotCheck(String(describing: error))
        }
    }

    /// `nil` for work-tool tokens: only Anthropic calls those services (1.0 spec §5.3).
    static func checkRequest(key: String, for kind: SecretKind) -> URLRequest? {
        switch kind {
        case .claudeAPIKey:
            var request = URLRequest(url: ClaudeEndpoints.models)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(ClaudeEndpoints.apiVersion, forHTTPHeaderField: "anthropic-version")
            return request
        case .sonioxAPIKey:
            var request = URLRequest(url: SonioxEndpoints.models)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            return request
        case .atlassianToken, .figmaToken:
            return nil
        }
    }
}
