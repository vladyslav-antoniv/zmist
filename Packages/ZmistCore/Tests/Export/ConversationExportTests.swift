import Foundation
import Testing
@testable import ZmistCore

/// The two formats of docs/contracts/json-export.md, byte for byte. A change
/// here that removes or renames a key, or changes a type, raises `version`.
struct ConversationExportTests {
    @Test func theSimpleFormatMatchesItsGoldenFile() async throws {
        let (database, id) = try await ExportFixture.make()
        let data = try await ConversationExport(database: database).json(conversationId: id, format: .simple)
        #expect(String(decoding: data, as: UTF8.self) == Self.simple)
    }

    @Test func theFullFormatMatchesItsGoldenFile() async throws {
        let (database, id) = try await ExportFixture.make()
        let data = try await ConversationExport(database: database).json(conversationId: id, format: .full)
        #expect(String(decoding: data, as: UTF8.self) == Self.full)
    }

    @Test func aConversationThatIsGoneIsAnErrorNotAnEmptyFile() async throws {
        let database = try AppDatabase.inMemory()
        await #expect(throws: ConversationStoreError.notFound(9)) {
            _ = try await ConversationExport(database: database).json(conversationId: 9, format: .simple)
        }
    }

    @Test func thePlainCopyHasOnlyWhatWasSaid() async throws {
        let (database, id) = try await ExportFixture.make()
        let messages = try await DatabaseConversationStore(database: database).messages(conversationId: id)
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(ConversationText.plain(messages, otherSideLabel: "Викладач", includeAnswers: false, timeZone: utc)
            == "[09:31] Викладач: А скільки він пропрацює?\n[09:31] Me: Хвилинку.")
    }

    @Test func theCopyWithAnswersAddsTypedQuestionsAndAnswersInTimeOrder() async throws {
        let (database, id) = try await ExportFixture.make()
        let messages = try await DatabaseConversationStore(database: database).messages(conversationId: id)
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(ConversationText.plain(messages.reversed(), otherSideLabel: "Викладач", includeAnswers: true, timeZone: utc) == """
            [09:31] Викладач: А скільки він пропрацює?
            [09:31] Me: Хвилинку.
            [09:31] Typed question: Яка напруга?
            [09:31] Quick answer: Близько чотирьох місяців.
            """)
    }

    static let simple = #"""
{
  "endedAt" : "2026-12-01T10:17:00Z",
  "format" : "zmist.conversation.simple",
  "messages" : [
    {
      "at" : "2026-12-01T09:31:02Z",
      "label" : "Викладач",
      "text" : "А скільки він пропрацює?",
      "who" : "them"
    },
    {
      "at" : "2026-12-01T09:31:05Z",
      "label" : "Me",
      "text" : "Хвилинку.",
      "who" : "me"
    },
    {
      "at" : "2026-12-01T09:31:07Z",
      "label" : "Typed question",
      "text" : "Яка напруга?",
      "who" : "question"
    },
    {
      "at" : "2026-12-01T09:31:09Z",
      "label" : "Quick answer",
      "text" : "Близько чотирьох місяців.",
      "who" : "zmist"
    }
  ],
  "space" : "Навчання",
  "startedAt" : "2026-12-01T09:30:00Z",
  "topic" : "Захист курсового",
  "version" : 1
}
"""#

    static let full = #"""
{
  "attachments" : [
    {
      "at" : "2026-12-01T09:31:08Z",
      "kind" : "screenshot",
      "usedByMessageId" : 4
    }
  ],
  "conversationId" : 1,
  "costNanodollars" : 505000,
  "endedAt" : "2026-12-01T10:17:00Z",
  "files" : [
    {
      "format" : "pdf",
      "mode" : "reads_in_full",
      "name" : "Вимоги 2026.pdf",
      "pages" : 6
    }
  ],
  "format" : "zmist.conversation.full",
  "messages" : [
    {
      "at" : "2026-12-01T09:31:02Z",
      "endedAt" : "2026-12-01T09:31:04Z",
      "id" : 1,
      "kind" : "utterance",
      "label" : "Викладач",
      "model" : null,
      "questionId" : null,
      "sources" : null,
      "text" : "А скільки він пропрацює?",
      "who" : "them"
    },
    {
      "at" : "2026-12-01T09:31:05Z",
      "endedAt" : "2026-12-01T09:31:06Z",
      "id" : 2,
      "kind" : "utterance",
      "label" : "Me",
      "model" : null,
      "questionId" : null,
      "sources" : null,
      "text" : "Хвилинку.",
      "who" : "me"
    },
    {
      "at" : "2026-12-01T09:31:07Z",
      "endedAt" : "2026-12-01T09:31:07Z",
      "id" : 3,
      "kind" : "typed_question",
      "label" : "Typed question",
      "model" : null,
      "questionId" : null,
      "sources" : null,
      "text" : "Яка напруга?",
      "who" : "question"
    },
    {
      "at" : "2026-12-01T09:31:09Z",
      "endedAt" : "2026-12-01T09:31:10Z",
      "id" : 4,
      "kind" : "quick_answer",
      "label" : "Quick answer",
      "model" : "claude-haiku-5-5",
      "questionId" : 1,
      "sources" : [
        {
          "file" : "Вимоги 2026.pdf",
          "page" : 3
        }
      ],
      "text" : "Близько чотирьох місяців.",
      "who" : "zmist"
    }
  ],
  "recordOnly" : false,
  "space" : "Навчання",
  "startedAt" : "2026-12-01T09:30:00Z",
  "summary" : "• 6 питань, на всі є відповіді.",
  "topic" : "Захист курсового",
  "usage" : [
    {
      "at" : "2026-12-01T09:31:09Z",
      "audioMilliseconds" : 0,
      "cacheReadTokens" : 40000,
      "cacheWriteTokens" : 0,
      "inputTokens" : 900,
      "model" : "claude-haiku-5-5",
      "outputTokens" : 30,
      "priceNanodollars" : 505000,
      "step" : "quick_answer"
    }
  ],
  "version" : 1
}
"""#
}
