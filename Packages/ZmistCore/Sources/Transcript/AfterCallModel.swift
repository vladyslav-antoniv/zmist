import Foundation
import Observation

/// Screen 13 «After the call»: the summary on request, the two copies, and
/// the conversation's files that can move into the space.
@MainActor
@Observable
public final class AfterCallModel {
    public enum Summary: Sendable, Equatable {
        case notWritten
        case writing
        case written(String)
        case failed(String)
    }

    public private(set) var summary: Summary
    public private(set) var files: [Material] = []
    public private(set) var problem: String?

    private let conversationId: Int64
    private let otherSideLabel: String
    private let summarizer: AfterCallSummarizer
    private let conversations: any ConversationStore
    private let repository: MaterialRepository

    public init(conversation: Conversation, otherSideLabel: String, environment: AnswerEnvironment) {
        conversationId = conversation.id ?? -1
        self.otherSideLabel = otherSideLabel
        summary = conversation.afterCallSummary.map(Summary.written) ?? .notWritten
        summarizer = AfterCallSummarizer(environment: environment)
        conversations = environment.conversations
        repository = MaterialRepository(database: environment.database)
    }

    /// The summary key or button. A press while one is being written sends nothing.
    public func writeSummary() async {
        guard summary != .writing else { return }
        summary = .writing
        do {
            summary = .written(try await summarizer.writeSummary(conversationId: conversationId))
        } catch AfterCallSummaryError.nothingWasSaid {
            summary = .failed(String(localized: "Nothing was said in this conversation."))
        } catch AfterCallSummaryError.dailyLimitReached {
            summary = .failed(String(localized: "The daily limit is reached. Raise it in Settings to write the summary."))
        } catch {
            summary = .failed(String(describing: error))
        }
    }

    public func copyText(includeAnswers: Bool) async throws -> String {
        let messages = try await conversations.messages(conversationId: conversationId)
        return ConversationText.plain(messages, otherSideLabel: otherSideLabel, includeAnswers: includeAnswers)
    }

    public func loadFiles() async {
        do {
            files = try await repository.materials(of: .conversation(conversationId))
        } catch {
            problem = String(describing: error)
        }
    }

    public func moveToSpace(fileId: Int64) async {
        do {
            if try await repository.moveToSpace(fileId: fileId) == .alreadyInSpace {
                problem = String(localized: "Already in this space")
            }
        } catch {
            problem = String(describing: error)
        }
        await loadFiles()
    }
}
