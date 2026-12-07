import Foundation
import Testing
@testable import ZmistCore

@MainActor
struct PendingMaterialsTests {
    private func controller(_ database: AppDatabase, materials: any MaterialAdding) -> RecordingController {
        RecordingController(conversations: DatabaseConversationStore(database: database), materials: materials) {
            RecordingSession.Dependencies(
                sources: [SilentAudioSource(channel: .them)], speech: ScriptedSpeechProvider(lines: []),
                utterances: DatabaseUtteranceStore(database: database), usage: DatabaseUsageRecorder(database: database)
            )
        }
    }

    @Test func anUnsupportedFormatIsRefusedWhenPicked() {
        let pending = PendingMaterials()
        pending.add([.file(URL(fileURLWithPath: "/tmp/lecture.mp4"))])
        #expect(pending.items.isEmpty)
        #expect(pending.refusal?.contains("Video") == true)
    }

    @Test func theSameFilePickedTwiceIsListedOnce() {
        let pending = PendingMaterials()
        let url = URL(fileURLWithPath: "/tmp/slides.pptx")
        pending.add([.file(url)])
        pending.add([.file(url)])
        #expect(pending.items.map(\.source) == [.file(url)])
        #expect(pending.refusal != nil)
    }

    @Test func materialsPickedBeforeTheCallJoinTheConversationNotTheSpace() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book))
        let pdf = try FixtureFactory.pdf([.init(text: FixtureFactory.prose(1))], in: try FixtureFactory.folder())
        let recording = controller(database, materials: pipeline)
        let model = try #require(await recording.startRecording(
            space: space, topic: "Захист", recordOnly: true,
            materials: [.file(pdf), .pastedText(name: "Вимоги", text: FixtureFactory.prose(2))]
        ))
        let conversationId = try #require(model.conversation.id)
        let repository = MaterialRepository(database: database)
        var attached: [Material] = []
        for _ in 0..<500 where attached.count < 2 {
            attached = try await repository.materials(of: .conversation(conversationId))
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(Set(attached.map(\.name)) == ["note.pdf", "Вимоги"])
        #expect(try await repository.materials(of: .space(space.id!)).isEmpty)
        await recording.stopRecording()
    }

    @Test func aPickedFileThatCannotJoinIsABannerAndRecordingGoesOn() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book))
        let gone = FileManager.default.temporaryDirectory.appendingPathComponent("moved-away-\(UUID().uuidString).pdf")
        let recording = controller(database, materials: pipeline)
        let model = try #require(await recording.startRecording(space: space, topic: "", recordOnly: true, materials: [.file(gone)]))
        await waitUntilOnMain { !model.problems.isEmpty }
        #expect(model.problems.count == 1)
        guard case .materialNotAdded(let name, _) = model.problems.first else {
            Issue.record("expected materialNotAdded, got \(model.problems)")
            return
        }
        #expect(name == gone.lastPathComponent)
        #expect(model.isRecording)
        await recording.stopRecording()
    }
}
