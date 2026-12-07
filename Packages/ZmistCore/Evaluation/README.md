# Evaluation (1.0 spec §4.8)

What to do: write 30 questions over fixture files, each with the page that
holds the answer, then run

```
swift run --package-path Packages/ZmistCore zmist-eval Evaluation/questions.json <folder with the files>
```

It reads the Claude key from the Keychain, prepares the files (descriptions
and maps are paid, about $0.10 for a few hundred pages), runs page selection
plus the safety net for every question, prints each hit or miss and the hit
rate, and exits 1 below 95 %. The file core is not changed without rerunning it.

- Format: `questions.example.json` — `files`, then `questions` with `id`,
  `question`, `conversation` (`me: …` / `them: …` lines said before it),
  `file`, `page`, `reference` (for grading the answer text by hand).
- Fixture files are written for the purpose; nothing personal (CLAUDE.md
  «Security guardrails»).
- Quick and detailed answer correctness is graded by hand against
  `reference`; the runner measures only whether the right page was read.
