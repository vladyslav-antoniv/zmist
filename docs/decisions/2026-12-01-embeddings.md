# Embeddings until EmbeddingGemma ships

The spec (1.0 §3.7) names EmbeddingGemma 2 through Core ML. Tonight there is
no converted model and no SentencePiece tokenizer in Swift, and no new
dependency may be added.

**Chosen:** `Embedder` is a protocol. `CoreMLEmbedder` is written (model
URL + `EmbeddingTokenizer` protocol, 768 floats, `input_ids` /
`attention_mask` / `embedding` names) but not run. The app uses
`HashingEmbedder`: character trigrams hashed into 768 floats, normalized.
It finds shared word pieces, not meaning, so the vector half of search is
weaker than the spec intends until the model ships.

| Option | For | Against |
|--------|-----|---------|
| `HashingEmbedder` now, Core ML later (chosen) | Deterministic, local, free, testable; the whole pipeline runs | No semantic match ("battery" ≠ "акумулятор") |
| Apple `NLContextualEmbedding` | Built into macOS 14, semantic | Its assets download on first use; Ukrainian quality unknown; dimension differs from 768 |
| No vectors until the model ships | Honest | Breaks §3.7 and the safety net's second index |

Your call: which model file and tokenizer to ship, and whether
`NLContextualEmbedding` is worth a prototype (it is on the §9.1 list).
Switching changes vectors: re-embed every file (step 9) once.
