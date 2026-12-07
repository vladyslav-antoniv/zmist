import Foundation
import GRDB
import Testing
@testable import ZmistCore

struct SchemaTests {
    private func vectorBlob(_ value: Float) -> Data {
        let values = [Float](repeating: value, count: Budgets.embeddingDimensions)
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// The database keeps dates to the millisecond.
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Inserts a space, a conversation and a file with one page and one chunk.
    private func seed(_ db: Database) throws -> (space: Space, conversation: Conversation, file: Material, page: Page, chunk: Chunk) {
        var space = Space(name: "Навчання", icon: .book, description: "Курсові", aboutMe: "Студент", createdAt: start)
        try space.insert(db)
        var conversation = Conversation(spaceId: space.id!, topic: "Захист", startedAt: start)
        try conversation.insert(db)
        var file = Material(
            owner: .space(space.id!), name: "Методичка.pdf", format: .pdf,
            sha256: "abc", byteCount: 10, storedPath: "files/abc.pdf", addedAt: start
        )
        try file.insert(db)
        var page = Page(fileId: file.id!, number: 13, text: "Структурна схема метеостанції")
        try page.insert(db)
        var chunk = Chunk(pageId: page.id!, ordinal: 0, header: "[Методичка · Апаратна частина · p. 13]", text: page.text)
        try chunk.insert(db)
        try db.execute(
            sql: "INSERT INTO chunk_vectors(chunk_id, embedding) VALUES (?, ?)",
            arguments: [chunk.id!, vectorBlob(0.5)]
        )
        return (space, conversation, file, page, chunk)
    }

    @Test func emptyDatabaseMigratesAndEveryTableRoundTripsARow() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.write { db in
            let seeded = try seed(db)
            #expect(try Space.fetchOne(db, key: seeded.space.id) == seeded.space)
            #expect(try Conversation.fetchOne(db, key: seeded.conversation.id) == seeded.conversation)
            #expect(try Material.fetchOne(db, key: seeded.file.id) == seeded.file)
            #expect(try Page.fetchOne(db, key: seeded.page.id) == seeded.page)
            #expect(try Chunk.fetchOne(db, key: seeded.chunk.id) == seeded.chunk)

            let now = start
            var message = StoredMessage(
                conversationId: seeded.conversation.id!, kind: .detailedAnswer, text: "Відповідь",
                startedAt: now, endedAt: now, model: .opus,
                sources: [PageTag(fileId: seeded.file.id!, pageNumber: 13)]
            )
            try message.insert(db)
            #expect(try StoredMessage.fetchOne(db, key: message.id) == message)

            let map = FileMap(
                fileId: seeded.file.id!, fileLine: "Пояснювальна записка, 38 сторінок",
                sectionLines: "p. 10–15 · Апаратна частина", pageLines: "p. 13 · структурна схема", writtenAt: now
            )
            try map.insert(db)
            #expect(try FileMap.fetchOne(db, key: seeded.file.id) == map)

            var attachment = Attachment(
                conversationId: seeded.conversation.id!, kind: .screenshot, path: "shots/1.png",
                pixelWidth: 2_560, pixelHeight: 1_600, takenAt: now, usedByMessageId: message.id
            )
            try attachment.insert(db)
            #expect(try Attachment.fetchOne(db, key: attachment.id) == attachment)

            var usage = UsageEntry(
                conversationId: seeded.conversation.id!, messageId: message.id, step: .detailedAnswer,
                model: ClaudeModel.opus.rawValue, usage: TokenUsage(inputTokens: 9_000, outputTokens: 400),
                startedAt: now, durationMilliseconds: 6_200, price: Money(nanodollars: 44_000_000)
            )
            try usage.insert(db)
            #expect(try UsageEntry.fetchOne(db, key: usage.id) == usage)

            let vectorCount = try Int.fetchOne(db, sql: "SELECT count(*) FROM chunk_vectors")
            #expect(vectorCount == 1)
        }
    }

    @Test func deletingAFileRemovesItsPagesMapChunksWordIndexAndVectors() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.write { db in
            let seeded = try seed(db)
            try FileMap(fileId: seeded.file.id!, fileLine: "f", sectionLines: "s", pageLines: "p").insert(db)

            _ = try Material.deleteOne(db, key: seeded.file.id)

            #expect(try Page.fetchCount(db) == 0)
            #expect(try FileMap.fetchCount(db) == 0)
            #expect(try Chunk.fetchCount(db) == 0)
            #expect(try Int.fetchOne(db, sql: "SELECT count(*) FROM chunk_vectors") == 0)
            let wordHits = try Int.fetchOne(db, sql: "SELECT count(*) FROM chunks_fts WHERE chunks_fts MATCH 'метеостан'")
            #expect(wordHits == 0)
        }
    }

    @Test func trigramWordIndexFindsAUkrainianStemInsideAnotherCaseForm() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.write { db in
            _ = try seed(db)
            // The page says «метеостанції»; the question says «метеостанція».
            let hits = try Int.fetchOne(db, sql: "SELECT count(*) FROM chunks_fts WHERE chunks_fts MATCH 'метеостанці'")
            #expect(hits == 1)
        }
    }

    @Test func vectorSearchReturnsTheNearestChunk() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.write { db in
            let seeded = try seed(db)
            var other = Chunk(pageId: seeded.page.id!, ordinal: 1, header: "h", text: "інше")
            try other.insert(db)
            var opposite = [Float](repeating: 0.5, count: Budgets.embeddingDimensions)
            opposite[0] = -10
            let blob = opposite.withUnsafeBufferPointer { Data(buffer: $0) }
            try db.execute(sql: "INSERT INTO chunk_vectors(chunk_id, embedding) VALUES (?, ?)", arguments: [other.id!, blob])

            let nearest = try Int64.fetchOne(
                db,
                sql: "SELECT chunk_id FROM chunk_vectors WHERE embedding MATCH ? AND k = 1 ORDER BY distance",
                arguments: [vectorBlob(1)]
            )
            #expect(nearest == seeded.chunk.id)
        }
    }

    @Test func aFileCannotBelongToASpaceAndAConversationAtOnce() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.write { db in
            let seeded = try seed(db)
            #expect(throws: DatabaseError.self) {
                try db.execute(
                    sql: """
                    INSERT INTO files (space_id, conversation_id, name, format, sha256, byte_count, stored_path, status, added_at)
                    VALUES (?, ?, 'x', 'pdf', 'h', 1, 'p', 'processing', CURRENT_TIMESTAMP)
                    """,
                    arguments: [seeded.space.id, seeded.conversation.id]
                )
            }
        }
    }

    @Test func theSameFileTwiceInOneSpaceIsRejected() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.write { db in
            let seeded = try seed(db)
            var copy = seeded.file
            copy.id = nil
            #expect(throws: DatabaseError.self) { try copy.insert(db) }
        }
    }

    @Test func anUtteranceWithoutASpeakerIsRejected() throws {
        let database = try AppDatabase.inMemory()
        try database.writer.write { db in
            let seeded = try seed(db)
            var utterance = StoredMessage(
                conversationId: seeded.conversation.id!, kind: .utterance, text: "x", startedAt: Date(), endedAt: Date()
            )
            #expect(throws: DatabaseError.self) { try utterance.insert(db) }
        }
    }

    @Test func onDiskDatabaseKeepsRowsAcrossReopening() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("zmist.sqlite")
        do {
            let database = try AppDatabase.onDisk(at: url)
            try database.writer.write { db in _ = try seed(db) }
        }
        let reopened = try AppDatabase.onDisk(at: url)
        let spaces = try reopened.writer.read { db in try Space.fetchCount(db) }
        #expect(spaces == 1)
        let vectors = try reopened.writer.read { db in try Int.fetchOne(db, sql: "SELECT count(*) FROM chunk_vectors") }
        #expect(vectors == 1)
    }
}
