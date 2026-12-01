import Foundation
import ZmistCore

// The evaluation of 1.0 spec §4.8, with real keys from the Keychain.
//   swift run --package-path Packages/ZmistCore zmist-eval <questions.json> <folder with the files>
// It prepares the files (paid: descriptions and maps) and runs page selection
// for every question, then prints the hit rate. Keys never appear in output.

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    print("usage: zmist-eval <questions.json> <files folder>")
    exit(2)
}
let set = try EvaluationSet.load(URL(fileURLWithPath: arguments[1]))
let folder = URL(fileURLWithPath: arguments[2])
let work = FileManager.default.temporaryDirectory.appendingPathComponent("zmist-eval-\(UUID().uuidString)")
let database = try AppDatabase.onDisk(at: work.appendingPathComponent("eval.sqlite"))
let vault = KeychainKeyVault(service: "io.github.vladyslav-antoniv.zmist")
let client = ClaudeClient(vault: vault, transport: URLSessionTransport())
let usage = DatabaseUsageRecorder(database: database)
let preparation = HaikuPreparation(provider: client, usage: usage)
let folders = MaterialFolders(root: work)
let pipeline = IngestionPipeline(dependencies: .init(
    database: database, folders: folders, describer: preparation, mapWriter: preparation, counter: client, embedder: HashingEmbedder()
))
let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Evaluation", icon: .star))
var fileIds: [String: Int64] = [:]
for name in set.files {
    switch try await pipeline.add(.file(folder.appendingPathComponent(name)), owner: .space(space.id!)) {
    case .added(let id), .alreadyPresent(let id): fileIds[name] = id
    }
}
let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: space.id!, topic: "evaluation", at: Date(), recordOnly: false)
let materials = MaterialAnswers(database: database, folders: folders, embedder: HashingEmbedder(), provider: client)
let result = try await EvaluationRunner(materials: materials, space: space, conversationId: conversation.id!, fileIds: fileIds).run(set)
for row in result.rows {
    print("\(row.hit ? "✓" : "✗") \(row.id)  expected \(row.expected)  selected \(row.selected.joined(separator: ","))")
}
print(String(format: "hit rate %.1f%% — %@", result.hitRate * 100, result.passes ? "passes (≥ 95%)" : "FAILS (< 95%)"))
exit(result.passes ? 0 : 1)
