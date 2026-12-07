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

/// Screens in AppKit coordinates: a 1512×982 laptop at the origin.
struct ScreenGeometryTests {
    private let laptop = CGRect(x: 0, y: 0, width: 1_512, height: 982)

    @Test func onOneScreenARegionIsFlippedToTheTop() {
        let region = CGRect(x: 100, y: 800, width: 200, height: 100)
        #expect(ScreenGeometry.indexOfScreen(containing: CGPoint(x: region.midX, y: region.midY), frames: [laptop]) == 0)
        #expect(ScreenGeometry.pointsOnScreen(of: region, screenFrame: laptop) == CGRect(x: 100, y: 82, width: 200, height: 100))
    }

    @Test func aScreenAboveTheLaptopIsFoundAndItsRegionIsMeasuredFromItsOwnTop() {
        let above = CGRect(x: 0, y: 982, width: 1_920, height: 1_080)
        let region = CGRect(x: 300, y: 1_900, width: 400, height: 100)
        #expect(ScreenGeometry.indexOfScreen(containing: CGPoint(x: region.midX, y: region.midY), frames: [laptop, above]) == 1)
        #expect(ScreenGeometry.pointsOnScreen(of: region, screenFrame: above) == CGRect(x: 300, y: 62, width: 400, height: 100))
    }

    @Test func aTallerScreenBesideTheLaptopIsMeasuredFromItsOwnTopAndLeft() {
        let beside = CGRect(x: 1_512, y: 0, width: 1_920, height: 1_080)
        let region = CGRect(x: 1_612, y: 1_000, width: 100, height: 50)
        #expect(ScreenGeometry.indexOfScreen(containing: CGPoint(x: region.midX, y: region.midY), frames: [laptop, beside]) == 1)
        #expect(ScreenGeometry.pointsOnScreen(of: region, screenFrame: beside) == CGRect(x: 100, y: 30, width: 100, height: 50))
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

    private func model(_ scripts: [FakeAnswerProvider.Script]) async throws -> (ConversationModel, FakeAnswerProvider, MaterialFolders) {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book))
        let store = DatabaseConversationStore(database: database)
        let conversation = try await store.startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        let provider = FakeAnswerProvider(scripts)
        let model = ConversationModel(conversation: conversation, store: store, otherSideLabel: "Them")
        model.answers = AnswerCoordinator(conversation: conversation, dependencies: AnswerDependencies(
            provider: provider, conversations: store, usage: DatabaseUsageRecorder(database: database),
            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(), context: { AnswerContext(space: space) }
        ))
        return (model, provider, MaterialFolders(root: try FixtureFactory.folder()))
    }

    private func imageCounts(_ provider: FakeAnswerProvider) -> [Int] {
        provider.requests.map { $0.allBlocks.filter { if case .image = $0 { return true } else { return false } }.count }
    }

    @Test func aKeyWithNothingToAnswerLeavesTheScreenshotWaiting() async throws {
        let (model, provider, folders) = try await model([])
        await model.attachImage(try PendingImageMaker.make(fromData: FixtureFactory.jpeg(width: 800, height: 600)), kind: .screenshot, saveTo: folders)
        await model.askFromHotkey(.quick)
        #expect(model.answers?.cards.first?.state == .failed(.noQuestion))
        #expect(model.pendingImage != nil)
        #expect(provider.requests.isEmpty)
    }

    @Test func aFailedAnswerDoesNotCountAsTheScreenshotShown() async throws {
        let (model, provider, folders) = try await model([.failure(.overloaded), .answer("Так.", TokenUsage(inputTokens: 1))])
        await model.attachImage(try PendingImageMaker.make(fromData: FixtureFactory.jpeg(width: 800, height: 600)), kind: .screenshot, saveTo: folders)
        model.draft = "Що на слайді?"
        await model.askTyped(.quick)
        await waitUntilOnMain { model.answers?.cards.first?.state == .failed(.claude(.overloaded)) }
        model.draft = "А далі?"
        await model.askTyped(.quick)
        await waitUntilOnMain { model.answers?.cards.count == 2 && model.answers?.cards[1].state == .finished }
        #expect(!provider.requests[1].allBlocks.contains(.text(Prompts.earlierScreenshot)))
    }

    @Test func tryAgainSendsTheSameScreenshot() async throws {
        let (model, provider, folders) = try await model([.failure(.overloaded), .answer("Так.", TokenUsage(inputTokens: 1))])
        await model.attachImage(try PendingImageMaker.make(fromData: FixtureFactory.jpeg(width: 800, height: 600)), kind: .screenshot, saveTo: folders)
        model.draft = "Що на слайді?"
        await model.askTyped(.quick)
        await waitUntilOnMain { model.answers?.cards.first?.state == .failed(.claude(.overloaded)) }
        let failed = try #require(model.answers?.cards.first)
        await model.answers?.tryAgain(failed)
        await waitUntilOnMain { model.answers?.cards.count == 2 && model.answers?.cards[1].state == .finished }
        #expect(imageCounts(provider) == [1, 1])
    }
}
