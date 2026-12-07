import CoreML
import Foundation

/// A local embedder with no model file: character trigrams hashed into a
/// fixed vector. It finds shared word pieces, not meaning — the stand-in until
/// the EmbeddingGemma model ships (docs/decisions/2026-12-01-embeddings.md).
public struct HashingEmbedder: Embedder {
    public let dimensions = Budgets.embeddingDimensions

    public init() {}

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        texts.map(vector)
    }

    func vector(_ text: String) -> [Float] {
        var vector = [Float](repeating: 0, count: dimensions)
        let letters = Array(" " + text.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " } + " ")
        guard letters.count >= 3 else { return vector }
        for index in 0...(letters.count - 3) {
            let trigram = String(letters[index..<index + 3])
            vector[Int(Self.stableHash(trigram) % UInt64(dimensions))] += 1
        }
        let norm = vector.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return norm > 0 ? vector.map { $0 / norm } : vector
    }

    /// FNV-1a: the same text gives the same vector in every run.
    static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }
}

/// Turns text into the token ids a Core ML embedding model expects.
public protocol EmbeddingTokenizer: Sendable {
    func tokenIds(_ text: String, maxLength: Int) -> [Int32]
}

/// EmbeddingGemma through Core ML (1.0 spec §3.7). Needs the compiled model
/// and its tokenizer, which do not ship yet; written, not run.
public struct CoreMLEmbedder: Embedder, @unchecked Sendable {
    public let dimensions = Budgets.embeddingDimensions
    private let model: MLModel
    private let tokenizer: any EmbeddingTokenizer

    public init(compiledModelURL: URL, tokenizer: any EmbeddingTokenizer) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        model = try MLModel(contentsOf: compiledModelURL, configuration: configuration)
        self.tokenizer = tokenizer
    }

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        try texts.map { text in
            let ids = tokenizer.tokenIds(text, maxLength: Budgets.embeddingMaxTokens)
            let input = try MLMultiArray(shape: [1, NSNumber(value: Budgets.embeddingMaxTokens)], dataType: .int32)
            let mask = try MLMultiArray(shape: [1, NSNumber(value: Budgets.embeddingMaxTokens)], dataType: .int32)
            for index in 0..<Budgets.embeddingMaxTokens {
                input[index] = NSNumber(value: index < ids.count ? ids[index] : 0)
                mask[index] = NSNumber(value: index < ids.count ? 1 : 0)
            }
            let output = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_ids": input, "attention_mask": mask]))
            guard let embedding = output.featureValue(for: "embedding")?.multiArrayValue, embedding.count == dimensions else {
                throw EmbedderError.unexpectedOutput
            }
            return (0..<dimensions).map { Float(truncating: embedding[$0]) }
        }
    }
}

public enum EmbedderError: Error, Equatable, Sendable {
    case unexpectedOutput
    /// macOS has no such model.
    case modelUnavailable
    /// The model's files are not on this Mac yet; they download on request.
    case assetsMissing
}
