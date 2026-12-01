import Foundation
import NaturalLanguage

/// Apple's on-device contextual embedding (macOS 14). One model per script:
/// Ukrainian text goes to the Cyrillic model, English to the Latin one. A
/// text's vector is the mean of its token vectors, normalized. Compared with
/// `HashingEmbedder` in docs/decisions/2026-12-01-embeddings.md.
public struct NLContextualEmbedder: Embedder, @unchecked Sendable {
    public let dimensions: Int
    private let cyrillic: NLContextualEmbedding
    private let latin: NLContextualEmbedding
    /// One model for every text, whatever its script; for comparisons.
    private let only: NLContextualEmbedding?

    public init() throws {
        try self.init(onlyScript: nil)
    }

    init(onlyScript: NLScript?) throws {
        guard let cyrillic = NLContextualEmbedding(script: .cyrillic), let latin = NLContextualEmbedding(script: .latin) else {
            throw EmbedderError.modelUnavailable
        }
        guard cyrillic.dimension == latin.dimension else { throw EmbedderError.unexpectedOutput }
        for model in [cyrillic, latin] {
            guard model.hasAvailableAssets else { throw EmbedderError.assetsMissing }
            try model.load()
        }
        self.cyrillic = cyrillic
        self.latin = latin
        self.dimensions = cyrillic.dimension
        switch onlyScript {
        case .cyrillic?: only = cyrillic
        case .latin?: only = latin
        default: only = nil
        }
    }

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        try texts.map(vector)
    }

    func vector(_ text: String) throws -> [Float] {
        let model = only ?? (Self.isMostlyCyrillic(text) ? cyrillic : latin)
        let result = try model.embeddingResult(for: text, language: nil)
        var sum = [Double](repeating: 0, count: dimensions)
        var count = 0
        result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { tokenVector, _ in
            for index in 0..<min(dimensions, tokenVector.count) { sum[index] += tokenVector[index] }
            count += 1
            return true
        }
        guard count > 0 else { return [Float](repeating: 0, count: dimensions) }
        let norm = sum.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return sum.map { Float(norm > 0 ? $0 / norm : 0) }
    }

    static func isMostlyCyrillic(_ text: String) -> Bool {
        var cyrillicLetters = 0
        var otherLetters = 0
        for scalar in text.unicodeScalars where CharacterSet.letters.contains(scalar) {
            if (0x0400...0x04FF).contains(scalar.value) { cyrillicLetters += 1 } else { otherLetters += 1 }
        }
        return cyrillicLetters > otherLetters
    }
}
