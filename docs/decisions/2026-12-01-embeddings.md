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

## Day run: `NLContextualEmbedding` measured (2026-12-01)

`NLContextualEmbedder` (`SearchIndex/NLContextualEmbedder.swift`) puts
Apple's contextual embedding behind `Embedder`: Ukrainian text goes to the
Cyrillic model, other text to the Latin one, and a text's vector is the
mean of its token vectors. What the SDK header says, and this Mac showed:

- One model per script. Ukrainian is in the Cyrillic model, English in the
  Latin one, so their vectors are not in one space.
- Both models give 512 floats; our vector table holds 768.
- The Latin assets were on this Mac; the Cyrillic ones were not and came
  from Apple on the first `requestAssets()`. After that it runs offline.
- Apple's header itself says: "For semantic similarity tasks, consider
  using `NLEmbedding`."

**Numbers.** 20 query–passage pairs written for this
(`Tests/SearchIndex/EmbeddingComparisonTests.swift`): 8 Ukrainian, 6
English, 6 across languages (3 each way). Each query ranks all 20 passages.
Random choice would give R@1 0.05 and MRR ≈ 0.18. Run with
`ZMIST_EMBEDDING_COMPARISON=1 swift test --filter EmbeddingComparison`.

| Embedder | All: R@1 / R@3 / MRR | Ukrainian R@1 / MRR | English R@1 / MRR | Cross-language R@1 / MRR |
|----------|----------------------|---------------------|-------------------|--------------------------|
| `HashingEmbedder` | 0.15 / 0.30 / 0.30 | 0.25 / 0.39 | 0.17 / 0.40 | 0.00 / 0.08 |
| Contextual, model by script | 0.20 / 0.30 / 0.34 | 0.12 / 0.32 | 0.50 / 0.63 | 0.00 / 0.07 |
| Contextual, Cyrillic model for all | 0.05 / 0.30 / 0.23 | 0.12 / 0.24 | 0.00 / 0.23 | 0.00 / 0.20 |
| Contextual, Latin model for all | 0.20 / 0.35 / 0.33 | 0.12 / 0.30 | 0.50 / 0.63 | 0.00 / 0.07 |

**Chosen: keep `HashingEmbedder`.** The contextual embedding is not clearly
better: better on English, worse on Ukrainian — the language that matters
most here — and no better than hashing across languages («акумулятор» ↔
"battery" still fails). Adopting it would also need a new vector table
(512) and a re-embed, and a first-run download of the Cyrillic model. No
vectors were changed.

What this means for search: the word index (FTS5) and Haiku's page
selection do the finding; vectors add little until a real multilingual
embedding model ships (EmbeddingGemma, as the spec says). Cross-language
questions depend on Haiku, which reads the maps and the conversation.

