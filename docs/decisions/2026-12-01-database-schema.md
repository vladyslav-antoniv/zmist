# Database schema (v1)

All tables of 1.0 spec §5.1 «Tables» in one migration
(`Packages/ZmistCore/Sources/Storage/Schema.swift`). Choices that shape the
data model:

1. **Integer ids everywhere.** Page tags are `f<fileId>:<page>` (§4.2); a
   short integer keeps tags cheap in tokens. UUIDs would cost ~10 tokens per tag.
2. **Money as whole nanodollars (`Int64`).** Every per-token price in §7.1 is
   a whole number of nanodollars ($0.01 per million = 10 n$), so sums are
   exact. Doubles would drift; cents are too coarse for a $0.0002 description.
3. **A conversation's cost is not stored**; it is the sum of its `usage_log`
   rows. §5.1 lists "cost" under `conversations`; a second copy would drift
   from the log. Same for file preparation cost.
4. **Maps are stored as text** (`file_line`, `section_lines`, `page_lines`):
   they go into prompts as text and are never queried line by line.
5. **A file belongs to a space or to a conversation, never both** (a CHECK).
   The same hash twice in one owner is rejected by a unique index — the
   "Already in this space" case of §6.3.
6. **`files.completed_step`** holds the last finished pipeline step, so
   processing resumes after a restart (§3.3 step 2).
7. **The word index is FTS5 with external content** over `chunks`, kept in
   step by triggers; the vectors table is cleaned by the same delete trigger.
   Deleting a file cascades to pages, map, chunks, word index and vectors
   (tested).
8. **Space switches** are columns: `pregenerate` (off by default, guardrail),
   `record_only_by_default`, `work_tools`. The mockup's «Answer to "Zmist…"»
   switch is left out: it would generate without a key press, which the
   guardrail forbids. See the report, «Plan vs spec».
