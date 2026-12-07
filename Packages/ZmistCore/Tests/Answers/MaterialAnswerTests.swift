import Foundation
import GRDB
import Testing
@testable import ZmistCore

struct MaterialAnswerTests {
    private let usage = TokenUsage(inputTokens: 500, outputTokens: 10)

    private func setup(_ sources: [MaterialSource], provider: FakeAnswerProvider) async throws
        -> (MaterialAnswers, Space, Int64, AppDatabase, [Int64]) {
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book))
        var ids: [Int64] = []
        for source in sources {
            if case .added(let id) = try await pipeline.add(source, owner: .space(space.id!)) { ids.append(id) }
        }
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        let answers = MaterialAnswers(database: database, folders: folders, embedder: HashingEmbedder(), provider: provider)
        return (answers, space, conversation.id!, database, ids)
    }

    private let window = ConversationWindow(summary: "", utterances: [])

    @Test func theQuickModelReadsTextAndDescriptionsButNeverAnImage() async throws {
        let folder = try FixtureFactory.folder()
        let pdf = try FixtureFactory.pdf([.init(text: FixtureFactory.prose(1)), .init(text: "", drawing: .photo)], in: folder)
        let (answers, space, conversationId, _, ids) = try await setup([.file(pdf)], provider: FakeAnswerProvider([]))
        let context = try await answers.context(space: space, conversationId: conversationId)
        let system = HaikuPromptLayout.system(context)
        #expect(!system.contains { if case .image = $0 { return true } else { return false } })
        let text = context.readsInFull.compactMap { if case .text(let t, _, _) = $0 { return t } else { return nil } }.joined()
        #expect(text.contains("⟦f\(ids[0]):1⟧"))
        #expect(text.contains("Picture: Скан сторінки 2"))
        #expect(context.readsInFull.allSatisfy { if case .text(_, .counted, _) = $0 { return true } else { return false } })
        #expect(!context.pageMaps.isEmpty)
    }

    @Test func whenEverythingFitsThePageBudgetThereIsNoSelection() async throws {
        let provider = FakeAnswerProvider([])
        let (answers, space, conversationId, _, ids) = try await setup([.pastedText(name: "a", text: FixtureFactory.prose(1, paragraphs: 4))], provider: provider)
        let pages = try await answers.detailedPages(question: "Живлення?", window: window, callStart: Date(), space: space,
                                                    conversationId: conversationId, reusedTags: nil, wider: false)
        #expect(provider.requests.isEmpty)
        #expect(pages.selectionUsage == nil)
        #expect(pages.tags.map(\.fileId) == Array(repeating: ids[0], count: pages.tags.count))
    }

    @Test func selectionPlusSafetyNetNeighborPageAndCeiling() async throws {
        let textbook = (1...80).map { "# Розділ \($0)\n" + FixtureFactory.prose($0, paragraphs: 4) }.joined(separator: "\n\n")
        let provider = FakeAnswerProvider([])
        let (answers, space, conversationId, _, ids) = try await setup([.pastedText(name: "Підручник", text: textbook)], provider: provider)
        let id = ids[0]
        let scripted = FakeAnswerProvider([.answer("f\(id):5,f\(id):40", usage)])
        let answers2 = answers.replacingProvider(scripted)
        let pages = try await answers2.detailedPages(question: "Сторінка 70 акумулятор", window: window, callStart: Date(), space: space,
                                                     conversationId: conversationId, reusedTags: nil, wider: false)
        #expect(pages.selectionUsage == usage)
        #expect(Array(pages.tags.prefix(2)) == [PageTag(fileId: id, pageNumber: 5), PageTag(fileId: id, pageNumber: 40)])
        #expect(pages.tags.count > 2, "the safety net adds search pages")
        let weight = pages.blocks.reduce(0) { $0 + RequestGuard.tokens(of: $1) }
        #expect(weight <= Budgets.detailedPagesTokenCeiling)
        #expect(scripted.requests.first?.purpose == .pageSelection)
        #expect(scripted.requests.first?.maxTokens == Budgets.pageSelectionMaxTokens)
    }

    @Test func aPageThatStopsMidSentenceBringsTheNextOne() {
        let page = { (number: Int, text: String) in
            PageAssembler.Candidate(page: Page(fileId: 1, number: number, text: text, weightTokens: 100), fileName: "n")
        }
        let pages = [PageTag(fileId: 1, pageNumber: 3): page(3, "Таблиця 2. Споживання | 12 мА"), PageTag(fileId: 1, pageNumber: 4): page(4, "| 3 мА |."),
                     PageTag(fileId: 1, pageNumber: 9): page(9, "Повне речення.")]
        let assembled = PageAssembler.assemble(order: [PageTag(fileId: 1, pageNumber: 3), PageTag(fileId: 1, pageNumber: 9)], pages: pages, wider: false)
        #expect(assembled.tags.map(\.pageNumber) == [3, 4, 9])
    }

    @Test func widerTakesUpToTwentyPages() {
        let pages = Dictionary(uniqueKeysWithValues: (1...30).map { n in
            (PageTag(fileId: 1, pageNumber: n), PageAssembler.Candidate(page: Page(fileId: 1, number: n, text: "Речення.", weightTokens: 100), fileName: "n"))
        })
        let order = (1...30).map { PageTag(fileId: 1, pageNumber: $0) }
        #expect(PageAssembler.assemble(order: order, pages: pages, wider: true).tags.count == Budgets.widerMaxPages)
        #expect(PageAssembler.assemble(order: order, pages: pages, wider: false).tags.count < Budgets.widerMaxPages)
    }

    @Test func aVisualPageTravelsWithItsImage() async throws {
        let pdf = try FixtureFactory.pdf([.init(text: FixtureFactory.prose(1, paragraphs: 2), drawing: .diagram)], in: try FixtureFactory.folder())
        let (answers, space, conversationId, _, _) = try await setup([.file(pdf)], provider: FakeAnswerProvider([]))
        let pages = try await answers.detailedPages(question: "схема", window: window, callStart: Date(), space: space,
                                                    conversationId: conversationId, reusedTags: nil, wider: false)
        #expect(pages.images.count == 1)
    }

    @Test func aMissingPageImageCostsThePageItsPictureNotTheAnswer() async throws {
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book))
        let pdf = try FixtureFactory.pdf([.init(text: FixtureFactory.prose(1, paragraphs: 2), drawing: .diagram)], in: try FixtureFactory.folder())
        guard case .added = try await pipeline.add(.file(pdf), owner: .space(space.id!)) else { Issue.record("not added"); return }
        let visual = try #require(try await database.writer.read { db in try Page.filter(Column("is_visual") == true).fetchOne(db) })
        try FileManager.default.removeItem(at: folders.url(try #require(visual.imagePath)))
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        let answers = MaterialAnswers(database: database, folders: folders, embedder: HashingEmbedder(), provider: FakeAnswerProvider([]))
        let pages = try await answers.detailedPages(question: "схема", window: window, callStart: Date(), space: space,
                                                    conversationId: conversation.id!, reusedTags: nil, wider: false)
        #expect(pages.images.isEmpty)
        #expect(pages.tags.contains(visual.tag))
        #expect(pages.blocks.count == pages.tags.count)
    }
}

@MainActor
struct DetailedAnswerFlowTests {
    private let usage = TokenUsage(inputTokens: 5_000, outputTokens: 300)

    private func coordinator(_ provider: FakeAnswerProvider) async throws -> (AnswerCoordinator, AppDatabase, Int64) {
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book, detailedModel: .opus))
        guard case .added(let fileId) = try await pipeline.add(.pastedText(name: "Записка", text: FixtureFactory.prose(1, paragraphs: 4)), owner: .space(space.id!)) else {
            throw IngestionError.empty
        }
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        let materials = MaterialAnswers(database: database, folders: folders, embedder: HashingEmbedder(), provider: provider)
        let coordinator = AnswerCoordinator(conversation: conversation, dependencies: AnswerDependencies(
            provider: provider, conversations: DatabaseConversationStore(database: database), usage: DatabaseUsageRecorder(database: database),
            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(),
            context: { try await materials.context(space: space, conversationId: conversation.id!) }, materials: materials
        ))
        return (coordinator, database, fileId)
    }

    @Test func stoppingDuringPageSelectionIsAStopAndTheSelectionIsLogged() async throws {
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book, detailedModel: .sonnet))
        let textbook = (1...80).map { "# Розділ \($0)\n" + FixtureFactory.prose($0, paragraphs: 4) }.joined(separator: "\n\n")
        guard case .added(let fileId) = try await pipeline.add(.pastedText(name: "Підручник", text: textbook), owner: .space(space.id!)) else {
            throw IngestionError.empty
        }
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        let gate = ManualTimeSource()
        let provider = FakeAnswerProvider([.gated(gate, "f\(fileId):5", TokenUsage(inputTokens: 20_000, outputTokens: 5))])
        let materials = MaterialAnswers(database: database, folders: folders, embedder: HashingEmbedder(), provider: provider)
        let coordinator = AnswerCoordinator(conversation: conversation, dependencies: AnswerDependencies(
            provider: provider, conversations: DatabaseConversationStore(database: database), usage: DatabaseUsageRecorder(database: database),
            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(),
            context: { try await materials.context(space: space, conversationId: conversation.id!) }, materials: materials
        ))
        await coordinator.handle(KeyPress(kind: .detailed, origin: .typed("Сторінка 70 акумулятор")))
        await waitUntil { gate.sleeperCount == 1 }
        try #require(gate.sleeperCount == 1, "page selection is on its way")
        coordinator.stopAll()
        gate.advance(by: .seconds(1))
        var steps: [UsageStep] = []
        for _ in 0..<1_000 where steps.isEmpty {
            steps = try await database.writer.read { db in try UsageEntry.fetchAll(db).map(\.step) }
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        #expect(steps == [.pageSelection])
        #expect(coordinator.cards.first?.state == .stopped)
        #expect(provider.requests.count == 1)
    }

    @Test func atMostOneToolRound() async throws {
        let provider = FakeAnswerProvider([
            .tool(name: "search", input: #"{"query":"живлення"}"#, usage),
            .tool(name: "search", input: #"{"query":"ще"}"#, usage),
            .answer("never", usage),
        ])
        let (coordinator, database, _) = try await coordinator(provider)
        await coordinator.handle(KeyPress(kind: .detailed, origin: .typed("Живлення?")))
        await waitUntilOnMain { coordinator.cards.first?.state != .streaming }
        #expect(provider.requests.count == 2)
        let second = try #require(provider.requests.last)
        #expect(second.messages.last?.content.contains { if case .toolResult = $0 { return true } else { return false } } == true)
        let logged = try await database.writer.read { db in try UsageEntry.filter(Column("step") == "detailed_answer").fetchCount(db) }
        #expect(logged == 2)
    }

    @Test func citationsBecomeSourceChips() async throws {
        let provider = FakeAnswerProvider([])
        let (coordinator, _, fileId) = try await coordinator(provider)
        provider.replaceScripts([.cited("Кілька місяців.", source: "zmist://f\(fileId)/1", usage)])
        await coordinator.handle(KeyPress(kind: .detailed, origin: .typed("Скільки працює?")))
        await waitUntilOnMain { coordinator.cards.first?.state == .finished }
        #expect(coordinator.cards.first?.sources == [PageTag(fileId: fileId, pageNumber: 1)])
    }

    @Test func theDetailedRequestCarriesOriginalPagesAndNoCache() async throws {
        let provider = FakeAnswerProvider([.answer("Висновок.", usage)])
        let (coordinator, _, _) = try await coordinator(provider)
        await coordinator.handle(KeyPress(kind: .detailed, origin: .typed("Живлення?")))
        await waitUntilOnMain { coordinator.cards.first?.state == .finished }
        let request = try #require(provider.requests.first)
        #expect(request.allBlocks.contains { if case .searchResult = $0 { return true } else { return false } })
        #expect(request.allBlocks.allSatisfy { $0.cache == nil })
        #expect(request.tools.map(\.name) == ["open_pages", "search"])
    }
}
