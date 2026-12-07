import Foundation
import GRDB

/// Pages for the detailed answer, with what page selection cost.
public struct DetailedPages: Sendable, Equatable {
    public let blocks: [ContentBlock]
    public let images: [EncodedImage]
    public let tags: [PageTag]
    /// Nil when selection was skipped (everything fits, or a quick answer's tags were reused).
    public let selectionUsage: TokenUsage?
    public let selectionMilliseconds: Int64
}

/// A step after page selection failed. The selection was billed all the
/// same, and this is what it cost.
public struct SelectionBilledError: Error {
    public let usage: TokenUsage
    public let reason: any Error
}

/// What answers need from the file core (1.0 spec §4.1–§4.3).
public protocol MaterialAnswerSource: Sendable {
    func context(space: Space, conversationId: Int64) async throws -> AnswerContext
    /// For the quick answer: the 4 best pages of «searched» files, original text.
    func quickPages(question: String, space: Space, conversationId: Int64) async throws -> [ContentBlock]
    func detailedPages(question: String, window: ConversationWindow, callStart: Date, space: Space, conversationId: Int64,
                       reusedTags: [PageTag]?, wider: Bool) async throws -> DetailedPages
    /// The `open_pages` tool: pages by tag.
    func openPages(_ tags: [PageTag], space: Space, conversationId: Int64) async throws -> [ContentBlock]
    /// The `search` tool: local search, best pages.
    func searchPages(_ query: String, space: Space, conversationId: Int64) async throws -> [ContentBlock]
}

public struct MaterialAnswers: MaterialAnswerSource {
    private let database: AppDatabase
    private let folders: MaterialFolders
    private let search: SearchIndex
    private let provider: any AnswerProvider

    public init(database: AppDatabase, folders: MaterialFolders, embedder: any Embedder, provider: any AnswerProvider) {
        self.database = database
        self.folders = folders
        self.search = SearchIndex(database: database, embedder: embedder)
        self.provider = provider
    }

    public func context(space: Space, conversationId: Int64) async throws -> AnswerContext {
        guard let spaceId = space.id else { return AnswerContext(space: space) }
        return MaterialContext.context(space: space, loaded: try await MaterialContext.load(database, spaceId: spaceId, conversationId: conversationId))
    }

    public func quickPages(question: String, space: Space, conversationId: Int64) async throws -> [ContentBlock] {
        let loaded = try await load(space, conversationId)
        guard !loaded.searchedFileIds.isEmpty else { return [] }
        let hits = try await search.search(question, fileIds: loaded.searchedFileIds, limit: Budgets.quickSearchPages)
        return try await candidates(hits.map(\.tag), loaded).sorted { $0.key < $1.key }.map { tag, candidate in
            .text("⟦\(tag)⟧ «\(candidate.fileName)»\n" + IngestionPipeline.readableText(candidate.page),
                  weight: candidate.page.weightTokens.map(TokenWeight.counted) ?? .estimated)
        }
    }

    public func detailedPages(question: String, window: ConversationWindow, callStart: Date, space: Space, conversationId: Int64,
                              reusedTags: [PageTag]?, wider: Bool) async throws -> DetailedPages {
        let loaded = try await load(space, conversationId)
        let allTags = loaded.allFiles.compactMap(\.id).flatMap { id in (loaded.pages[id] ?? []).map(\.tag) }
        guard !allTags.isEmpty else { return DetailedPages(blocks: [], images: [], tags: [], selectionUsage: nil, selectionMilliseconds: 0) }
        let everything = try await candidates(allTags, loaded)
        let totalWeight = everything.values.reduce(0) { $0 + PageAssembler.weight(of: $1) }
        var order: [PageTag]
        var usage: TokenUsage?
        let started = Date()
        if totalWeight <= Budgets.detailedPagesTokenCeiling {
            // Everything fits: every page goes, no selection (§4.2).
            order = allTags
        } else if let reusedTags, !reusedTags.isEmpty, !wider {
            order = reusedTags
        } else {
            // Not stopped with the answer: a selection sent is billed, and only
            // one that finishes says what it cost.
            let selection = try await Task {
                try await selectPages(question: question, window: window, callStart: callStart, space: space, loaded: loaded, wider: wider)
            }.value
            order = selection.tags
            usage = selection.usage
        }
        do {
            try Task.checkCancellation()
            let safetyNet = try await search.search(question, fileIds: loaded.allFiles.compactMap(\.id), limit: Budgets.safetyNetSearchPages)
            order += safetyNet.map(\.tag).filter { !order.contains($0) }
        } catch {
            guard let usage else { throw error }
            throw SelectionBilledError(usage: usage, reason: error)
        }
        let assembled = PageAssembler.assemble(order: order, pages: everything, wider: wider)
        let images = assembled.tags.compactMap { tag in everything[tag].flatMap { pageImage(tag, $0.page) } }
        return DetailedPages(blocks: assembled.blocks, images: images, tags: assembled.tags, selectionUsage: usage,
                             selectionMilliseconds: Int64(Date().timeIntervalSince(started) * 1_000))
    }

    public func openPages(_ tags: [PageTag], space: Space, conversationId: Int64) async throws -> [ContentBlock] {
        let loaded = try await load(space, conversationId)
        let found = try await candidates(Array(tags.prefix(Budgets.selectionMaxPages)), loaded)
        return PageAssembler.assemble(order: tags, pages: found, wider: false).blocks
    }

    public func searchPages(_ query: String, space: Space, conversationId: Int64) async throws -> [ContentBlock] {
        let loaded = try await load(space, conversationId)
        let hits = try await search.search(query, fileIds: loaded.allFiles.compactMap(\.id), limit: Budgets.safetyNetSearchPages)
        return PageAssembler.assemble(order: hits.map(\.tag), pages: try await candidates(hits.map(\.tag), loaded), wider: false).blocks
    }

    /// The same materials asked through another provider (tests, or a model switch).
    func replacingProvider(_ provider: any AnswerProvider) -> MaterialAnswers {
        MaterialAnswers(database: database, folders: folders, search: search, provider: provider)
    }

    private init(database: AppDatabase, folders: MaterialFolders, search: SearchIndex, provider: any AnswerProvider) {
        self.database = database
        self.folders = folders
        self.search = search
        self.provider = provider
    }

    private func load(_ space: Space, _ conversationId: Int64) async throws -> MaterialContext.Loaded {
        guard let spaceId = space.id else { throw ConversationStoreError.notFound(-1) }
        return try await MaterialContext.load(database, spaceId: spaceId, conversationId: conversationId)
    }

    /// Haiku names the pages, with the same cached prefix as the quick answer.
    private func selectPages(question: String, window: ConversationWindow, callStart: Date, space: Space,
                             loaded: MaterialContext.Loaded, wider: Bool) async throws -> (tags: [PageTag], usage: TokenUsage) {
        var snippets: [ContentBlock] = []
        if !loaded.searchedFileIds.isEmpty {
            let hits = try await search.search(question, fileIds: loaded.searchedFileIds, limit: Budgets.selectionSearchSnippets)
            snippets = [.text("Search snippets:\n" + hits.map { "\($0.tag): \($0.snippet.prefix(Budgets.snippetCharacters))" }.joined(separator: "\n"))]
        }
        let request = HaikuPromptLayout.request(
            purpose: .pageSelection, context: MaterialContext.context(space: space, loaded: loaded), window: window, callStart: callStart,
            foundPages: snippets, task: Prompts.selectionTask(question: question)
        )
        let result = try await BackgroundRequest.collect(request, provider: provider)
        let limit = wider ? Budgets.widerMaxPages : Budgets.selectionMaxPages
        return (Array(PageTagParser.parseList(result.text).prefix(limit)), result.usage)
    }

    private func candidates(_ tags: [PageTag], _ loaded: MaterialContext.Loaded) async throws -> [PageTag: PageAssembler.Candidate] {
        var result: [PageTag: PageAssembler.Candidate] = [:]
        let names = Dictionary(uniqueKeysWithValues: loaded.allFiles.compactMap { file in file.id.map { ($0, file.name) } })
        for tag in Set(tags) {
            guard let page = loaded.pages[tag.fileId]?.first(where: { $0.number == tag.pageNumber }), let name = names[tag.fileId] else { continue }
            result[tag] = PageAssembler.Candidate(page: page, fileName: name)
        }
        return result
    }

    /// The image of a chosen visual page. An image file that is gone or
    /// broken costs the page its picture, not the whole answer: its text
    /// still travels.
    private func pageImage(_ tag: PageTag, _ page: Page) -> EncodedImage? {
        guard page.isVisual, let path = page.imagePath else { return nil }
        do {
            let data = try Data(contentsOf: folders.url(path))
            let decoded = try ImageEncoding.cgImage(from: data)
            return EncodedImage(jpeg: data, pixelWidth: decoded.width, pixelHeight: decoded.height)
        } catch {
            DebugLog.write("answers: the image of page \(tag) cannot be read; its text goes alone")
            return nil
        }
    }
}
