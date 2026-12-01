import Foundation
import Observation

/// Screen 14 «History»: the space's conversations, search, delete.
@MainActor
@Observable
public final class HistoryModel {
    public private(set) var rows: [HistoryRow] = []
    public private(set) var isLoaded = false
    public private(set) var problem: String?
    public var query = ""

    private let spaceId: Int64
    private let history: ConversationHistory
    private var loads = 0

    public init(spaceId: Int64, history: ConversationHistory) {
        self.spaceId = spaceId
        self.history = history
    }

    /// Answers can come back out of order while the user types; only the
    /// newest one is shown.
    public func reload() async {
        loads += 1
        let load = loads
        let query = self.query
        do {
            let found = try await history.rows(spaceId: spaceId, matching: query)
            guard load == loads else { return }
            rows = found
            isLoaded = true
            problem = nil
        } catch {
            guard load == loads else { return }
            problem = String(describing: error)
        }
    }

    public func delete(conversationId: Int64) async {
        do {
            try await history.delete(conversationId: conversationId)
        } catch {
            problem = String(describing: error)
        }
        await reload()
    }
}
