# Zmist 1.0

## Why

During a call — a thesis defense, a client meeting, a stand-up — a person is
asked things they have the answer to somewhere in their files. Zmist listens,
shows the conversation as a chat, and on a hotkey answers from those files,
naming the page. It must be fast enough to use mid-sentence, accurate enough to
say out loud, and cheap enough to leave on.

## The decisions in a few lines

- **Native, no server.** One Swift app. The user pastes two API keys (Claude,
  Soniox); they live in the Keychain.
- **Two channels.** The microphone is "me"; the call app's audio is "them".
  Speakers on the other side are not told apart.
- **Two answers.** Quick: Haiku, 1–2 sentences, ~1 s. Detailed: Sonnet by
  default or Opus (chosen per space), points with sources, 5–10 s.
- **Answers come from original pages.** Derived data only finds pages.
- **The cheap model reads a lot, the expensive one reads little and exact.**
  Haiku holds up to 70,000 tokens of material in its cache and names the pages
  that matter. Opus or Sonnet gets about 8 of those pages in the original.
- **Caching only on Haiku.** The detailed model never writes to a cache.
- **Everything that can run on the Mac does, once**: text extraction, search
  index, vectors, page rendering.
- **Nothing is generated without a key press.**
- **The user sees the price** of each answer and each conversation.

## Sections

| §  | File                             | What it holds                                              | Read before touching        |
|----|----------------------------------|------------------------------------------------------------|-----------------------------|
| 1  | `1-product.md`                   | What Zmist does and does not do; glossary                 | anything user-facing        |
| 2  | `2-audio-and-transcription.md`   | Capture, permissions, Soniox, reconnects                   | `AudioCapture`, `Transcription` |
| 3  | `3-file-core.md`                 | What is made from a file, the pipeline, file modes, search | `FileIngestion`, `SearchIndex` |
| 4  | `4-answers.md`                   | Quick answer, page selection, detailed answer, caching     | `Answers`, `Claude`         |
| 5  | `5-data-and-storage.md`          | Database tables, folders, what leaves the Mac              | any migration               |
| 6  | `6-ui.md`                        | Screens, hotkeys, edge cases                               | `App/`                      |
| 7  | `7-costs-and-limits.md`          | Prices, the cost meter, the daily limit                    | `Costs`                     |
| 8  | `8-distribution-and-security.md` | Signing, updates, CI, what never enters the repository     | CI, release                 |
| 9  | `9-roadmap.md`                   | Stages with a "done when" check; what to prove on a prototype | starting a stage         |
