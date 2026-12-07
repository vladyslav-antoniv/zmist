import Foundation
import GRDB

/// Builds the Haiku context of 1.0 spec §4.5 from a space's and a
/// conversation's materials: maps, «reads in full» text with page tags, and
/// visual pages as descriptions — never images in the quick model's cache.
enum MaterialContext {
    struct Loaded {
        let spaceFiles: [Material]
        let conversationFiles: [Material]
        let pages: [Int64: [Page]]
        let maps: [Int64: FileMap]

        var allFiles: [Material] { spaceFiles + conversationFiles }
        var searchedFileIds: [Int64] { allFiles.filter { $0.mode == .searched }.compactMap(\.id) }
    }

    static func load(_ database: AppDatabase, spaceId: Int64, conversationId: Int64) async throws -> Loaded {
        try await database.writer.read { db in
            let space = try MaterialRepository.request(.space(spaceId)).order(Column("added_at")).fetchAll(db)
            let conversation = try MaterialRepository.request(.conversation(conversationId)).order(Column("added_at")).fetchAll(db)
            let ids = (space + conversation).compactMap(\.id)
            let pages = try Page.filter(ids.contains(Column("file_id")) && Column("enabled") == true).order(Column("number")).fetchAll(db)
            let maps = try FileMap.filter(ids.contains(Column("file_id"))).fetchAll(db)
            return Loaded(spaceFiles: space.filter { $0.status != .failed }, conversationFiles: conversation.filter { $0.status != .failed },
                          pages: Dictionary(grouping: pages, by: \.fileId), maps: Dictionary(uniqueKeysWithValues: maps.map { ($0.fileId, $0) }))
        }
    }

    static func context(space: Space, loaded: Loaded) -> AnswerContext {
        let mapped = loaded.allFiles.compactMap { file -> ContentBlock? in
            guard let id = file.id, let map = loaded.maps[id], !map.pageLines.isEmpty else { return nil }
            let lines = map.pageLines.components(separatedBy: "\n").map { "f\(id) " + $0 }.joined(separator: "\n")
            return .text("File f\(id) «\(file.name)»: \(map.fileLine)\n\(lines)")
        }
        let full = loaded.spaceFiles.filter { $0.mode == .readsInFull && $0.status == .ready }.flatMap { fullText($0, loaded) }
        let conversation = loaded.conversationFiles.flatMap { file -> [ContentBlock] in
            // A file mid-call: its raw text joins at once if it fits (1.0 spec §3.9).
            file.mode == .readsInFull || file.status == .processing ? fullText(file, loaded) : []
        }
        let sections = loaded.allFiles.compactMap { file -> String? in
            guard let id = file.id, let map = loaded.maps[id], !map.sectionLines.isEmpty else { return nil }
            return "File f\(id) «\(file.name)»: \(map.fileLine)\n" + map.sectionLines
        }
        return AnswerContext(space: space, pageMaps: mapped, readsInFull: full, conversationMaterials: conversation, sectionMaps: sections)
    }

    private static func fullText(_ file: Material, _ loaded: Loaded) -> [ContentBlock] {
        guard let id = file.id else { return [] }
        return (loaded.pages[id] ?? []).map { page in
            let text = "⟦f\(id):\(page.number)⟧ «\(file.name)»\n" + IngestionPipeline.readableText(page)
            return .text(text, weight: page.weightTokens.map(TokenWeight.counted) ?? .estimated)
        }
    }
}
