# Stage 4 contract — file core

```
 MaterialSource ─▶ IngestionPipeline (steps 1–9 of §3.3, resumable)
                     ├ PageExtractor per format (PDF, DOCX, PPTX, TXT/MD, CSV, image, pasted)
                     ├ VisualPageDetector (text < 200 chars, or ink outside text > 3 %)
                     ├ PageDescriber (Haiku)        ├ TokenCounter (count_tokens)
                     ├ MapWriter (Haiku)            └ Chunker + Embedder ─▶ SearchIndex (FTS5 + vec0)
 FileModePlanner (70,000 «reads in full», in the order added, manual switch refused with the amount)
 MaterialsContext ─▶ AnswerContext (maps, full texts, conversation materials)
 PageSelector (Haiku, same prefix) ∪ SearchIndex top 3 ─▶ PageAssembler (neighbor page, 10k ceiling,
     visual images) ─▶ detailed request with search_result pages, one tool round, "Wider"
```

## Tests

| Test | Bug it catches |
|------|----------------|
| SHA-256: the same file twice → "already present", nothing processed | double preparation cost |
| restart mid-pipeline resumes from the last finished step, pays nothing twice | lost or doubled work after a crash |
| deleting a file removes the copy, page images, pages, map, chunks, vectors | files of a deleted file stay on disk |
| PDF text pages / scan / picture-only / diagram / ruled table → visual or not | a diagram answered from text only, or every page sent as an image |
| DOCX headings become sections; tables become rows; text split ≈600 tokens inside sections | a part crossing a heading |
| PPTX: slide text and speaker notes, one page per slide, in slide order | slides out of order |
| CSV: 200 rows per page, at most 2,000 rows | a 100k-row sheet in the cache |
| unsupported formats are refused with the reason | a video "processed" into nothing |
| chunks never cross a page and start with `[file · section · p. N]` | a hit pointing at the wrong page |
| trigram query finds another Ukrainian case form | "метеостанція" missing "метеостанції" |
| rank fusion prefers pages found by both indexes | one index's noise on top |
| modes: auto fill in order added; a switch that does not fit is refused with the amount to free; a disabled page leaves the budget | a 5× Haiku bill, or a silent refusal |
| a file added mid-call goes to the conversation layer, «searched» when it does not fit, space files untouched | the space cache rewritten mid-call |
| Haiku context: full files as page text with tags, visual pages as descriptions, never an image | images in the quick model's cache |
| detailed assembly: selection ∪ search top 3, neighbor page when text ends mid-sentence, ≤ 10,000 tokens, visual pages with image | answers from half a table; a $1 answer |
| selection skipped when everything fits the page budget; reused after a quick answer to the same question | paying for a selection that cannot help |
| one tool round at most | an agent loop on Opus prices |
| "Wider" sends up to 20 pages | Wider that is not wider |
| every fixture scenario gets its expected weight class and mode | §3.5 behaving differently from the plan |
| evaluation: the 30-question file format loads and the runner scores recall@selection | an evaluation that cannot be run |
