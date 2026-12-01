import CoreGraphics
import Foundation
import GRDB
import Testing
@testable import ZmistCore

struct PendingImageTests {
    @Test func theQuickModelGetsA1280PixelCopyAndTheDetailedOneTheOriginal() throws {
        let image = try ImageEncoding.cgImage(from: FixtureFactory.jpeg(width: 2_880, height: 1_800))
        let pending = try PendingImageMaker.make(from: image)
        #expect(pending.original.pixelWidth == 2_880)
        #expect(max(pending.reduced.pixelWidth, pending.reduced.pixelHeight) == Budgets.imageLongSidePixels)
        #expect(pending.reduced.pixelHeight == 800)
    }

    @Test func aRegionInPointsBecomesPixelsOnARetinaDisplay() {
        let rect = PendingImageMaker.pixelRect(for: CGRect(x: 100, y: 50, width: 200, height: 100),
                                               displayBounds: CGRect(x: 0, y: 0, width: 1_440, height: 900), imageWidth: 2_880, imageHeight: 1_800)
        #expect(rect == CGRect(x: 200, y: 100, width: 400, height: 200))
    }

    @Test func aRegionPastTheEdgeIsCutToTheImage() {
        let rect = PendingImageMaker.pixelRect(for: CGRect(x: 1_400, y: 0, width: 200, height: 100),
                                               displayBounds: CGRect(x: 0, y: 0, width: 1_440, height: 900), imageWidth: 1_440, imageHeight: 900)
        #expect(rect.maxX == 1_440)
    }
}

@MainActor
struct ScreenshotAnswerTests {
    @Test func aScreenshotGoesIntoOneAnswerAndLaterOnesGetAMention() async throws {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book))
        let store = DatabaseConversationStore(database: database)
        let conversation = try await store.startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        let provider = FakeAnswerProvider([.answer("Схема.", TokenUsage(inputTokens: 1)), .answer("Ще.", TokenUsage(inputTokens: 1))])
        let model = ConversationModel(conversation: conversation, store: store, otherSideLabel: "Them")
        model.answers = AnswerCoordinator(conversation: conversation, dependencies: AnswerDependencies(
            provider: provider, conversations: store, usage: DatabaseUsageRecorder(database: database),
            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(), context: { AnswerContext(space: space) }
        ))
        let folders = MaterialFolders(root: try FixtureFactory.folder())
        await model.attachImage(try PendingImageMaker.make(fromData: FixtureFactory.jpeg(width: 2_000, height: 1_000)), kind: .screenshot, saveTo: folders)
        #expect(model.pendingImage != nil)

        model.draft = "Що на слайді?"
        await model.askTyped(.quick)
        await waitUntilOnMain { model.answers?.cards.first?.state == .finished }
        #expect(model.pendingImage == nil)
        model.draft = "А далі?"
        await model.askTyped(.quick)
        await waitUntilOnMain { model.answers?.cards.count == 2 && model.answers?.cards[1].state == .finished }

        let images = provider.requests.map { $0.allBlocks.filter { if case .image = $0 { return true } else { return false } }.count }
        #expect(images == [1, 0])
        #expect(provider.requests[1].allBlocks.contains(.text(Prompts.earlierScreenshot)))
        let image = try #require(provider.requests[0].allBlocks.compactMap { block -> Int? in
            if case .image(_, let width, _) = block { return width } else { return nil }
        }.first)
        #expect(image == Budgets.imageLongSidePixels)
        let attachment = try await database.writer.read { db in try Attachment.fetchOne(db) }
        let firstAnswer = try await database.writer.read { db in try StoredMessage.filter(Column("kind") == "quick_answer").order(Column("id")).fetchOne(db) }
        #expect(attachment?.usedByMessageId == firstAnswer?.id)
        #expect(FileManager.default.fileExists(atPath: folders.url(attachment?.path ?? "").path))
    }
}
