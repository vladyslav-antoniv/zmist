import Foundation
import GRDB
import Testing
@testable import ZmistCore

/// Every upload scenario of the plan, generated in code, with the weight
/// class and mode 1.0 spec §3.5 promises for it.
struct ScenarioTests {
    struct Scenario: Sendable, CustomTestStringConvertible {
        let name: String
        let make: @Sendable (URL) throws -> [MaterialSource]
        let weightClass: FileModePlanner.WeightClass
        let mode: FileMode
        var testDescription: String { name }
    }

    static let scenarios: [Scenario] = [
        Scenario(name: "small PDF", make: { folder in
            [.file(try FixtureFactory.pdf((1...5).map { .init(text: FixtureFactory.prose($0)) }, in: folder))]
        }, weightClass: .light, mode: .readsInFull),
        Scenario(name: "40 slides", make: { folder in
            [.file(try FixtureFactory.pptx(slides: (1...40).map { (text: "Слайд \($0): STM32, BME280, ESP32", notes: "", picture: $0 % 10 == 0) }, in: folder))]
        }, weightClass: .light, mode: .readsInFull),
        Scenario(name: "150 pages", make: { folder in
            [.file(try FixtureFactory.pdf((1...150).map { .init(text: FixtureFactory.prose($0, paragraphs: 4)) }, in: folder))]
        }, weightClass: .medium, mode: .readsInFull),
        Scenario(name: "1,200 pages", make: { folder in
            [.file(try FixtureFactory.pdf((1...1_200).map { .init(text: FixtureFactory.prose($0, paragraphs: 3)) }, in: folder, name: "textbook.pdf"))]
        }, weightClass: .heavy, mode: .searched),
        Scenario(name: "photos only", make: { folder in
            let url = folder.appendingPathComponent("board.jpg")
            try FixtureFactory.jpeg().write(to: url)
            return [.file(url)]
        }, weightClass: .light, mode: .readsInFull),
        Scenario(name: "a scan", make: { folder in
            [.file(try FixtureFactory.pdf((1...3).map { _ in .init(text: "", drawing: .photo) }, in: folder, name: "scan.pdf"))]
        }, weightClass: .light, mode: .readsInFull),
        Scenario(name: "text files", make: { folder in
            [.file(try FixtureFactory.write(FixtureFactory.prose(1, paragraphs: 20), in: folder, name: "notes.md"))]
        }, weightClass: .light, mode: .readsInFull),
        Scenario(name: "a spreadsheet over 2,000 rows", make: { folder in
            [.file(try FixtureFactory.xlsx([FixtureFactory.readings("Заміри", count: 2_999)], in: folder))]
        }, weightClass: .light, mode: .readsInFull),
        Scenario(name: "pasted text", make: { _ in
            [.pastedText(name: "Вимоги", text: FixtureFactory.prose(7, paragraphs: 10))]
        }, weightClass: .light, mode: .readsInFull),
    ]

    @Test(arguments: scenarios)
    func eachScenarioGetsItsWeightClassAndMode(_ scenario: Scenario) async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        for source in try scenario.make(try FixtureFactory.folder()) {
            _ = try await pipeline.add(source, owner: .space(spaceId))
        }
        let file = try #require(try await MaterialRepository(database: database).materials(of: .space(spaceId)).first)
        #expect(file.status == .ready, "\(file.failure ?? "")")
        let weight = try #require(file.weightTokens)
        #expect(FileModePlanner.weightClass(weight) == scenario.weightClass, "weight \(weight)")
        #expect(file.mode == scenario.mode)
    }

    @Test func aFileMidCallJoinsTheConversationAndIsSearchedWhenTheSpaceLeftNoRoom() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let folder = try FixtureFactory.folder()
        _ = try await pipeline.add(.file(try FixtureFactory.pdf((1...150).map { .init(text: FixtureFactory.prose($0, paragraphs: 6)) }, in: folder)), owner: .space(spaceId))
        let spaceBefore = try await MaterialRepository(database: database).materials(of: .space(spaceId))
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: spaceId, topic: "", at: Date(), recordOnly: false)
        let slides = try FixtureFactory.pdf((1...60).map { .init(text: FixtureFactory.prose($0, paragraphs: 8)) }, in: folder, name: "mid-call.pdf")
        _ = try await pipeline.add(.file(slides), owner: .conversation(conversation.id!))
        let midCall = try #require(try await MaterialRepository(database: database).materials(of: .conversation(conversation.id!)).first)
        let left = Budgets.readsInFullTokens - (spaceBefore.first?.weightTokens ?? 0)
        #expect(spaceBefore.first?.mode == .readsInFull)
        #expect((midCall.weightTokens ?? 0) > left, "mid-call \(midCall.weightTokens ?? 0), left \(left)")
        #expect(midCall.mode == .searched)
        let spaceAfter = try await MaterialRepository(database: database).materials(of: .space(spaceId))
        #expect(spaceAfter.map(\.mode) == spaceBefore.map(\.mode))
    }

    @Test func aTableKeepsItsRowCountSoACutCanBeShown() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let folder = try FixtureFactory.folder()
        _ = try await pipeline.add(.file(try FixtureFactory.xlsx([FixtureFactory.readings("Заміри", count: 2_999)], in: folder)), owner: .space(spaceId))
        let csv = "id,значення\n" + (1...9).map { "\($0),\($0 * 3)" }.joined(separator: "\n")
        _ = try await pipeline.add(.file(try FixtureFactory.write(csv, in: folder, name: "small.csv")), owner: .space(spaceId))
        _ = try await pipeline.add(.file(try FixtureFactory.pdf([.init(text: FixtureFactory.prose(1))], in: folder)), owner: .space(spaceId))
        let files = try await MaterialRepository(database: database).materials(of: .space(spaceId))
        #expect(files.map(\.tableRowCount) == [3_000, 10, nil])
        #expect(files.map(\.isTableCut) == [true, false, false])
    }

    @Test func aSwitchThatDoesNotFitIsRefusedWithTheAmountToFree() {
        let candidates = [FileModePlanner.Candidate(fileId: 1, weight: 50_000, userChoice: nil),
                          FileModePlanner.Candidate(fileId: 2, weight: 30_000, userChoice: nil)]
        #expect(FileModePlanner.plan(candidates, budget: Budgets.readsInFullTokens) == [1: .readsInFull, 2: .searched])
        #expect(FileModePlanner.checkSwitchToFull(2, candidates: candidates, budget: Budgets.readsInFullTokens) == .refused(needToFree: 10_000))
    }

    @Test func theUsersSwitchWinsOverTheOrderAdded() {
        let candidates = [FileModePlanner.Candidate(fileId: 1, weight: 50_000, userChoice: nil),
                          FileModePlanner.Candidate(fileId: 2, weight: 30_000, userChoice: .readsInFull)]
        #expect(FileModePlanner.plan(candidates, budget: Budgets.readsInFullTokens) == [1: .searched, 2: .readsInFull])
    }

    @Test func aSwitchedOffPageLeavesTheBudget() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        guard case .added(let fileId) = try await pipeline.add(.pastedText(name: "a", text: FixtureFactory.prose(1, paragraphs: 30)), owner: .space(spaceId)) else { return }
        let repository = MaterialRepository(database: database)
        let before = try await repository.materials(of: .space(spaceId)).first?.weightTokens ?? 0
        let first = try #require(try await repository.pages(fileId: fileId).first)
        try await repository.setPage(first.id!, enabled: false)
        let after = try await repository.materials(of: .space(spaceId)).first?.weightTokens ?? 0
        #expect(after == before - (first.weightTokens ?? 0))
    }
}
