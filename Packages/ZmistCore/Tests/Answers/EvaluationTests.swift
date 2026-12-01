import Foundation
import Testing
@testable import ZmistCore

struct EvaluationTests {
    @Test func theExampleSetLoads() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Evaluation/questions.example.json")
        let set = try EvaluationSet.load(url)
        #expect(set.questions.count == 3)
        #expect(set.questions.allSatisfy { set.files.contains($0.file) && $0.page > 0 })
    }

    @Test func theRunnerScoresWhetherTheExpectedPageWasSelected() async throws {
        let textbook = (1...80).map { "# Розділ \($0)\n" + FixtureFactory.prose($0, paragraphs: 4) }.joined(separator: "\n\n")
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "e", icon: .star))
        guard case .added(let fileId) = try await pipeline.add(.pastedText(name: "book", text: textbook), owner: .space(space.id!)) else { return }
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        let provider = FakeAnswerProvider([.answer("f\(fileId):7", TokenUsage(inputTokens: 100)), .answer("f\(fileId):9", TokenUsage(inputTokens: 100))])
        let materials = MaterialAnswers(database: database, folders: folders, embedder: HashingEmbedder(), provider: provider)
        let set = EvaluationSet(files: ["book"], questions: [
            .init(id: "a", question: "Що на сьомій?", conversation: [], file: "book", page: 7, reference: ""),
            .init(id: "b", question: "А на двадцятій?", conversation: ["me: так"], file: "book", page: 20, reference: ""),
        ])
        let result = try await EvaluationRunner(materials: materials, space: space, conversationId: conversation.id!, fileIds: ["book": fileId]).run(set)
        #expect(result.rows.map(\.hit) == [true, false])
        #expect(result.hitRate == 0.5)
        #expect(!result.passes)
    }

    @Test func aQuoteIsFoundForTheSourcePreview() {
        let text = "Живлення від акумулятора. Між вимірюваннями STM32 спить."
        let range = QuoteLocator.range(of: " між вимірюваннями STM32 спить. ", in: text)
        #expect(range.map { String(text[$0]) } == "Між вимірюваннями STM32 спить.")
    }
}
