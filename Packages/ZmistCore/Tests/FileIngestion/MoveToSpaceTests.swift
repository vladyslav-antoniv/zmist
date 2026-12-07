import Foundation
import Testing
@testable import ZmistCore

struct MoveToSpaceTests {
    @Test func aConversationFileJoinsItsSpaceAndTheModesAreReplanned() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: spaceId, topic: "", at: Date(), recordOnly: false)
        guard case .added(let fileId) = try await pipeline.add(.pastedText(name: "Вимоги", text: FixtureFactory.prose(1)), owner: .conversation(conversation.id!)) else {
            Issue.record("the file should be added")
            return
        }
        let repository = MaterialRepository(database: database)
        #expect(try await repository.moveToSpace(fileId: fileId) == .moved)
        #expect(try await repository.materials(of: .space(spaceId)).map(\.id) == [fileId])
        #expect(try await repository.materials(of: .conversation(conversation.id!)).isEmpty)
        #expect(try await repository.pages(fileId: fileId).isEmpty == false)
        #expect(try await repository.materials(of: .space(spaceId)).first?.mode == .readsInFull)
    }

    @Test func aFileAlreadyInTheSpaceIsNotAddedTwice() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: spaceId, topic: "", at: Date(), recordOnly: false)
        let text = MaterialSource.pastedText(name: "Вимоги", text: FixtureFactory.prose(1))
        _ = try await pipeline.add(text, owner: .space(spaceId))
        guard case .added(let fileId) = try await pipeline.add(text, owner: .conversation(conversation.id!)) else {
            Issue.record("the file should be added")
            return
        }
        let repository = MaterialRepository(database: database)
        #expect(try await repository.moveToSpace(fileId: fileId) == .alreadyInSpace)
        #expect(try await repository.materials(of: .space(spaceId)).count == 1)
        #expect(try await repository.materials(of: .conversation(conversation.id!)).count == 1)
    }
}
