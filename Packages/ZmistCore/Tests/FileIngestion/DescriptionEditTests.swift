import Foundation
import Testing
@testable import ZmistCore

struct DescriptionEditTests {
    @Test func aFixedDescriptionIsReweighedAndSearchable() async throws {
        let (pipeline, database, fake, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let pdf = try FixtureFactory.pdf([.init(text: "", drawing: .photo)], in: try FixtureFactory.folder())
        guard case .added(let fileId) = try await pipeline.add(.file(pdf), owner: .space(spaceId)) else { return }
        let repository = MaterialRepository(database: database)
        let page = try #require(try await repository.pages(fileId: fileId).first)
        let longer = String(repeating: "Структурна схема: BME280 → STM32 → ESP32. ", count: 20)
        try await pipeline.updateDescription(pageId: page.id!, text: longer)
        let after = try #require(try await repository.pages(fileId: fileId).first)
        #expect(after.description == longer)
        #expect((after.weightTokens ?? 0) > (page.weightTokens ?? 0))
        let file = try await repository.materials(of: .space(spaceId)).first
        #expect(file?.weightTokens == after.weightTokens)
        let hits = try await SearchIndex(database: database, embedder: HashingEmbedder()).search("ESP32", fileIds: [fileId], limit: 1)
        #expect(hits.count == 1)
        try await pipeline.redescribe(pageId: page.id!)
        #expect(fake.describeCalls == 2)
    }
}
