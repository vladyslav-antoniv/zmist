import Foundation

/// The evaluation of 1.0 spec §4.8: questions over the fixture files, each
/// with the page that holds its answer. Release needs the right page among
/// the selected ones in at least 95 % of cases.
public struct EvaluationSet: Codable, Sendable, Equatable {
    public struct Question: Codable, Sendable, Equatable {
        public let id: String
        public let question: String
        /// What was said before the question, as `them: …` / `me: …` lines.
        public let conversation: [String]
        /// The file name and page number the answer is on.
        public let file: String
        public let page: Int
        /// A short reference answer for grading by hand.
        public let reference: String
    }

    public let files: [String]
    public let questions: [Question]

    public static func load(_ url: URL) throws -> EvaluationSet {
        try JSONDecoder().decode(EvaluationSet.self, from: Data(contentsOf: url))
    }
}

public struct EvaluationResult: Codable, Sendable, Equatable {
    public struct Row: Codable, Sendable, Equatable {
        public let id: String
        public let expected: String
        public let selected: [String]
        public let hit: Bool
        public let selectionCost: Int64
    }

    public let rows: [Row]
    public var hitRate: Double { rows.isEmpty ? 0 : Double(rows.filter(\.hit).count) / Double(rows.count) }
    public var passes: Bool { hitRate >= Budgets.evaluationRequiredHitRate }
}

/// Runs every question through page selection plus the safety net — what
/// the detailed model would read — and checks the expected page is there.
public struct EvaluationRunner: Sendable {
    private let materials: MaterialAnswers
    private let space: Space
    private let conversationId: Int64
    private let fileIds: [String: Int64]

    public init(materials: MaterialAnswers, space: Space, conversationId: Int64, fileIds: [String: Int64]) {
        self.materials = materials
        self.space = space
        self.conversationId = conversationId
        self.fileIds = fileIds
    }

    public func run(_ set: EvaluationSet) async throws -> EvaluationResult {
        var rows: [EvaluationResult.Row] = []
        let start = Date()
        for question in set.questions {
            let utterances = (question.conversation + ["them: " + question.question]).enumerated().map { index, line in
                let speaker: Speaker = line.hasPrefix("me:") ? .me : .them
                let text = line.drop { $0 != ":" }.dropFirst().trimmingCharacters(in: .whitespaces)
                return StoredMessage(conversationId: conversationId, kind: .utterance, speaker: speaker, text: text,
                                     startedAt: start.addingTimeInterval(Double(index)), endedAt: start.addingTimeInterval(Double(index) + 1))
            }
            let pages = try await materials.detailedPages(
                question: question.question, window: ConversationWindow(summary: "", utterances: utterances), callStart: start,
                space: space, conversationId: conversationId, reusedTags: nil, wider: false
            )
            let expected = fileIds[question.file].map { PageTag(fileId: $0, pageNumber: question.page) }
            rows.append(EvaluationResult.Row(
                id: question.id, expected: "\(question.file) p. \(question.page)", selected: pages.tags.map(\.description),
                hit: expected.map(pages.tags.contains) ?? false,
                selectionCost: pages.selectionUsage.map { Pricing.price(of: $0, model: .haiku).nanodollars } ?? 0
            ))
        }
        return EvaluationResult(rows: rows)
    }
}
