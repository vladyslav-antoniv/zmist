import Foundation
import GRDB

/// A page found by local search. The model always gets the whole page.
public struct PageHit: Sendable, Equatable {
    public let pageId: Int64
    public let tag: PageTag
    /// The best chunk, for page selection's snippets.
    public let snippet: String
    public let score: Double
}

/// Word index and vectors over the same chunks, merged by reciprocal rank
/// fusion (1.0 spec §3.7). Only enabled pages of the given files are found.
public struct SearchIndex: Sendable {
    private let database: AppDatabase
    private let embedder: any Embedder

    public init(database: AppDatabase, embedder: any Embedder) {
        self.database = database
        self.embedder = embedder
    }

    public func search(_ query: String, fileIds: [Int64], limit: Int) async throws -> [PageHit] {
        guard !fileIds.isEmpty else { return [] }
        let candidates = limit * Budgets.searchCandidatesPerResult
        let words = try await wordRanks(query, fileIds: fileIds, limit: candidates)
        let vectors = try await vectorRanks(query, fileIds: fileIds, limit: candidates)
        let scores = RankFusion.fuse([words.map(\.chunkId), vectors.map(\.chunkId)])
        let byChunk = Dictionary((words + vectors).map { ($0.chunkId, $0) }, uniquingKeysWith: { first, _ in first })
        var best: [Int64: PageHit] = [:]
        for (chunkId, score) in scores {
            guard let row = byChunk[chunkId] else { continue }
            if let existing = best[row.pageId], existing.score >= score { continue }
            best[row.pageId] = PageHit(pageId: row.pageId, tag: PageTag(fileId: row.fileId, pageNumber: row.pageNumber), snippet: row.text, score: score)
        }
        return best.values.sorted { ($0.score, $1.tag) > ($1.score, $0.tag) }.prefix(limit).map { $0 }
    }

    struct ChunkRow: Sendable {
        let chunkId: Int64
        let pageId: Int64
        let fileId: Int64
        let pageNumber: Int
        let text: String
    }

    private static let chunkColumns = "chunks.id AS chunk_id, pages.id AS page_id, pages.file_id, pages.number, chunks.header || ' ' || chunks.text AS text"

    func wordRanks(_ query: String, fileIds: [Int64], limit: Int) async throws -> [ChunkRow] {
        guard let match = WordQuery.ftsExpression(for: query) else { return [] }
        return try await database.writer.read { db in
            try Row.fetchAll(db, sql: """
                SELECT \(Self.chunkColumns) FROM chunks_fts
                JOIN chunks ON chunks.id = chunks_fts.rowid JOIN pages ON pages.id = chunks.page_id
                WHERE chunks_fts MATCH ? AND pages.enabled = 1 AND pages.file_id IN (\(fileIds.map { _ in "?" }.joined(separator: ",")))
                ORDER BY bm25(chunks_fts) LIMIT ?
                """, arguments: StatementArguments([match] + fileIds.map { $0 as (any DatabaseValueConvertible)? } + [limit])).map(Self.row)
        }
    }

    func vectorRanks(_ query: String, fileIds: [Int64], limit: Int) async throws -> [ChunkRow] {
        guard let vector = try await embedder.embed([query]).first else { return [] }
        return try await database.writer.read { db in
            // vec0 cannot filter by file inside its search: ask for more, filter after.
            try Row.fetchAll(db, sql: """
                SELECT \(Self.chunkColumns) FROM (
                    SELECT chunk_id, distance FROM chunk_vectors WHERE embedding MATCH ? AND k = ?
                ) AS nearest
                JOIN chunks ON chunks.id = nearest.chunk_id JOIN pages ON pages.id = chunks.page_id
                WHERE pages.enabled = 1 AND pages.file_id IN (\(fileIds.map { _ in "?" }.joined(separator: ",")))
                ORDER BY nearest.distance LIMIT ?
                """, arguments: StatementArguments([VectorBlob.data(vector), limit * Budgets.vectorOverfetch]
                    + fileIds.map { $0 as (any DatabaseValueConvertible)? } + [limit])).map(Self.row)
        }
    }

    private static func row(_ row: Row) -> ChunkRow {
        ChunkRow(chunkId: row["chunk_id"], pageId: row["page_id"], fileId: row["file_id"], pageNumber: row["number"], text: row["text"])
    }
}

/// Reciprocal rank fusion: Σ 1 / (k + rank) over the lists an item is in.
enum RankFusion {
    static func fuse(_ lists: [[Int64]]) -> [Int64: Double] {
        var scores: [Int64: Double] = [:]
        for list in lists {
            for (rank, id) in list.enumerated() {
                scores[id, default: 0] += 1 / Double(Budgets.rankFusionK + rank + 1)
            }
        }
        return scores
    }
}

/// Builds the FTS5 query for a spoken question. SQLite has no Ukrainian
/// stemmer, so long words lose their last letters (the case ending) and the
/// trigram index finds them in any form: «метеостанція» → «метеостанці».
enum WordQuery {
    static func ftsExpression(for query: String) -> String? {
        let words = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let stems = Set(words.compactMap(stem)).sorted()
        guard !stems.isEmpty else { return nil }
        return stems.map { "\"\($0)\"" }.joined(separator: " OR ")
    }

    static func stem(_ word: String) -> String? {
        guard word.count >= Budgets.minimumSearchWordLength, !stopWords.contains(word) else { return nil }
        guard word.count > Budgets.stemmingMinimumWordLength else { return word }
        return String(word.dropLast(word.count > Budgets.stemmingMinimumWordLength + 2 ? 2 : 1))
    }

    static let stopWords: Set<String> = ["які", "яка", "який", "яке", "що", "але", "або", "для", "про", "чому", "коли", "where", "what", "which", "that", "the", "and", "with", "this", "from", "how", "you", "your", "ваш", "ваша", "його", "вона", "вони", "так", "там", "тут", "цей", "ця", "це"]
}
