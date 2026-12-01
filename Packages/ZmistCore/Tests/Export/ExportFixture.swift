import Foundation
import GRDB
@testable import ZmistCore

/// One finished conversation with every kind of row an export carries.
enum ExportFixture {
    static let start = ISO8601DateFormatter().date(from: "2026-12-01T09:30:00Z")!

    static func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    static func make() async throws -> (AppDatabase, Int64) {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(
            Space(name: "Навчання", icon: .book, otherSideName: "Викладач"))
        let id = try await database.writer.write { db -> Int64 in
            var conversation = Conversation(spaceId: space.id!, topic: "Захист курсового", startedAt: start, endedAt: at(47 * 60),
                                            afterCallSummary: "• 6 питань, на всі є відповіді.")
            try conversation.insert(db)
            let id = conversation.id!
            var file = Material(owner: .conversation(id), name: "Вимоги 2026.pdf", format: .pdf, sha256: "h", byteCount: 1,
                                storedPath: "files/h.pdf", mode: .readsInFull, status: .ready)
            try file.insert(db)
            for number in 1...6 {
                var page = Page(fileId: file.id!, number: number, section: "", text: "Сторінка \(number)", isVisual: false)
                try page.insert(db)
            }
            var question = StoredMessage(conversationId: id, kind: .utterance, speaker: .them, text: "А скільки він пропрацює?",
                                         startedAt: at(62), endedAt: at(64))
            try question.insert(db)
            var mine = StoredMessage(conversationId: id, kind: .utterance, speaker: .me, text: "Хвилинку.", startedAt: at(65), endedAt: at(66))
            try mine.insert(db)
            var typed = StoredMessage(conversationId: id, kind: .typedQuestion, text: "Яка напруга?", startedAt: at(67), endedAt: at(67))
            try typed.insert(db)
            var answer = StoredMessage(conversationId: id, kind: .quickAnswer, text: "Близько чотирьох місяців.", startedAt: at(69), endedAt: at(70),
                                       model: .haiku, sources: [PageTag(fileId: file.id!, pageNumber: 3)], questionMessageId: question.id)
            try answer.insert(db)
            var shot = Attachment(conversationId: id, kind: .screenshot, path: "shots/a.jpg", pixelWidth: 10, pixelHeight: 10,
                                  takenAt: at(68), usedByMessageId: answer.id)
            try shot.insert(db)
            var usage = UsageEntry(conversationId: id, messageId: answer.id, step: .quickAnswer, model: ClaudeModel.haiku.rawValue,
                                   usage: TokenUsage(inputTokens: 900, cacheReadTokens: 40_000, outputTokens: 30),
                                   startedAt: at(69), durationMilliseconds: 800, price: .dollars(0.000_505))
            try usage.insert(db)
            return id
        }
        return (database, id)
    }
}
