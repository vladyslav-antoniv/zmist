import Foundation
import Testing
@testable import ZmistCore

struct SpaceStoreTests {
    @Test func summariesCountFilesAndConversationsPerSpace() async throws {
        let database = try AppDatabase.inMemory()
        let store = DatabaseSpaceStore(database: database)
        let study = try await store.insertSpace(Space(name: "Study", icon: .book))
        _ = try await store.insertSpace(Space(name: "Work", icon: .briefcase))
        try await database.writer.write { db in
            var conversation = Conversation(spaceId: study.id!)
            try conversation.insert(db)
            var file = Material(owner: .space(study.id!), name: "a.pdf", format: .pdf, sha256: "h", byteCount: 1, storedPath: "p")
            try file.insert(db)
        }
        let summaries = try await store.spaceSummaries()
        #expect(summaries.map(\.space.name) == ["Study", "Work"])
        #expect(summaries[0].fileCount == 1)
        #expect(summaries[0].conversationCount == 1)
        #expect(summaries[1].fileCount == 0)
    }

    @Test func aSpaceWithABlankNameIsRefused() async throws {
        let store = DatabaseSpaceStore(database: try AppDatabase.inMemory())
        await #expect(throws: SpaceValidationError.emptyName) {
            _ = try await store.insertSpace(Space(name: "  ", icon: .star))
        }
    }

    @Test func aDescriptionOverTheLimitIsRefused() async throws {
        let store = DatabaseSpaceStore(database: try AppDatabase.inMemory())
        let long = String(repeating: "я", count: Budgets.spaceTextMaxCharacters + 1)
        await #expect(throws: SpaceValidationError.textTooLong(field: "description", limit: Budgets.spaceTextMaxCharacters)) {
            _ = try await store.insertSpace(Space(name: "x", icon: .star, description: long))
        }
    }

    @Test func aNewSpaceAnswersInDetailWithSonnet() async throws {
        let store = DatabaseSpaceStore(database: try AppDatabase.inMemory())
        let saved = try await store.insertSpace(Space(name: "Нова", icon: .chat))
        #expect(try await store.space(id: saved.id!)?.detailedModel == .sonnet)
    }

    @Test func theOtherSideNameIsSavedWithTheSpace() async throws {
        let store = DatabaseSpaceStore(database: try AppDatabase.inMemory())
        let saved = try await store.insertSpace(Space(name: "Навчання", icon: .book, otherSideName: "Викладач"))
        let read = try await store.space(id: saved.id!)
        #expect(read?.otherSideLabel == "Викладач")
    }

    @Test func aBlankOtherSideNameFallsBackToTheDefault() {
        #expect(Space(name: "x", icon: .star, otherSideName: "   ").otherSideLabel == Space.defaultOtherSideLabel)
    }

    @Test func anOtherSideNameOverTheLimitIsRefused() async throws {
        let store = DatabaseSpaceStore(database: try AppDatabase.inMemory())
        let long = String(repeating: "я", count: Budgets.otherSideNameMaxCharacters + 1)
        await #expect(throws: SpaceValidationError.textTooLong(field: "otherSideName", limit: Budgets.otherSideNameMaxCharacters)) {
            _ = try await store.insertSpace(Space(name: "x", icon: .star, otherSideName: long))
        }
    }

    @Test func deletingASpaceDeletesItsConversations() async throws {
        let database = try AppDatabase.inMemory()
        let store = DatabaseSpaceStore(database: database)
        let space = try await store.insertSpace(Space(name: "x", icon: .star))
        try await database.writer.write { db in
            var conversation = Conversation(spaceId: space.id!)
            try conversation.insert(db)
        }
        try await store.deleteSpace(id: space.id!)
        let left = try await database.writer.read { db in try Conversation.fetchCount(db) }
        #expect(left == 0)
    }
}

/// A store whose reads fail, to see that a failure is not shown as "no spaces".
struct FailingSpaceStore: SpaceStore {
    struct ReadFailed: Error {}
    func spaceSummaries() async throws -> [SpaceSummary] { throw ReadFailed() }
    func space(id: Int64) async throws -> Space? { throw ReadFailed() }
    func insertSpace(_ space: Space) async throws -> Space { throw ReadFailed() }
    func updateSpace(_ space: Space) async throws { throw ReadFailed() }
    func deleteSpace(id: Int64) async throws { throw ReadFailed() }
}

@MainActor
struct SpacesListModelTests {
    @Test func aFailedReadIsAnErrorNotAnEmptyList() async {
        let model = SpacesListModel(store: FailingSpaceStore())
        await model.reload()
        guard case .failed = model.state else {
            Issue.record("expected .failed, got \(model.state)")
            return
        }
    }

    @Test func aCreatedSpaceAppearsInTheList() async throws {
        let model = SpacesListModel(store: DatabaseSpaceStore(database: try AppDatabase.inMemory()))
        await model.createSpace(Space(name: "Study", icon: .book))
        guard case .loaded(let rows) = model.state else {
            Issue.record("expected rows")
            return
        }
        #expect(rows.map(\.space.name) == ["Study"])
    }
}
