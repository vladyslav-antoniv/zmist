# File core: choices the spec left open

1. **Page weights.** A file's weight is one `count_tokens` call per 200 pages
   (exact). Each page gets a share of it by characters, so page weights sum
   to the counted total. Per-page calls would be 1,200 requests for a
   textbook. Page weights are used for the 10,000-token ceiling and switched-
   off pages; small errors there cost little.
2. **Splitting text.** ~600-token parts and ~400-token chunks are cut by
   characters (`Budgets.splitCharactersPerToken = 3`) before anything is
   counted. Only the cut, never a weight or a price, uses this estimate.
3. **DOCX pictures** become visual pages after the text parts. Where each
   picture sits in the text is not kept.
4. ~~XLSX is refused.~~ Read since the day run (1.0 spec §3.8): shared
   strings and cells, no styles. The 2,000-row cut counts rows of the whole
   file, not of each sheet; hidden sheets are read like the others.
5. **Preparation approval.** Above $0.10 the app asks. Declined, the file
   gets no descriptions and an empty map, but is still counted, indexed and
   searched. The estimate counts one token per character (high).
6. **Description edits** recount the file (free) and re-index its chunks.
7. **Conversation files** fill what the space's «reads in full» files leave
   of 70,000; a file still preparing is read as raw text if it fits (§3.9).
8. **Haiku map format** is asked as `FILE:` / `SECTION:` / `PAGE:` lines and
   parsed; other lines are ignored.
9. **Selection snippets** for «searched» files are the best chunks, cut to
   200 characters each (30 of them, §4.2).

Finding, not a choice: the §3.4 rule "ink outside text > 3 %" missed thin
line drawings. Replaced by a shape rule: `2026-12-01-visual-pages.md`.
