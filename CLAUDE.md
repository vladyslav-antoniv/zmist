# CLAUDE.md

Zmist is a native macOS meeting assistant. It listens to a call, shows the
conversation as a chat, and answers from the user's own files on two hotkeys: a
quick answer (~1 s, Claude Haiku) and a detailed one (5–10 s, Claude Opus or
Sonnet). Swift 6, SwiftUI + AppKit, macOS 14.4+. No server: the app talks to
Soniox and to the Claude API directly, with the user's own keys.

The owner is Vladyslav. Talk to him in Ukrainian. Everything in the repository —
code, comments, docs, commit messages, PR text — is in English.

## Where truth lives

- `docs/specs/` — **canonical decisions.** Architecture, scope and plan change
  only through a spec, in the same PR as the code when possible.
  - `2026-12-01-zmist-1.0/` — the 1.0 design. Open `index.md` first. Read §3
    «File core» and §4 «Answers» before touching anything that reads files or
    builds a request; §9 «Roadmap» before starting a stage.
- `docs/design/` — **what it looks like.** A mockup of every screen in
  `screens/` and the full design document `plan-uk.html` (Ukrainian). Look at
  the mockup before building a screen. The spec decides behavior; where the
  two differ the spec wins, and the difference is a finding.
- **A spec is a folder**: `index.md` plus one file per top-level section, named
  by its number (`3-file-core.md` is §3). `index.md` stays short: why, the
  decisions in a few lines, a table of sections.
- **Section numbers are identifiers, not an order.** Once on `main` they never
  change. A new section takes the next free number; a removed one keeps its
  heading with a one-line pointer.
- **A spec reference is copied, not remembered.** Write the spec name and the
  first words of the heading next to the number:
  `1.0 spec §3.5 «File modes»`. `spec §3` with no spec named is not a reference.
- **A section is true today, or it starts with a pointer** to what replaced it.
  A new feature gets a new spec; what it makes false in an older one is marked
  there in the same PR.

## Core guardrails (never violate)

These are the foundation of the product. Each one needs a test that goes red if
it regresses.

- **An answer is written from original pages only.** The model sees the real
  page text and, for visual pages, the real image. The map, image descriptions
  and vectors exist only to *find* pages. Never answer from a summary. The one
  exception: the quick model reads the description of an image instead of the
  image (1.0 spec §4.1 «Quick answer»).
- **No cache writes on Opus or Sonnet. Ever.** A request to the detailed model
  carries no `cache_control`. A test fails if `usage` of a detailed answer shows
  one cache-write token. Caching exists only on Haiku.
- **A Haiku request stays under 100,000 input tokens**, cache reads included —
  above that the price is 5×. The «reads in full» budget is 70,000 tokens.
- **The quick-answer and page-selection requests share a byte-identical
  prefix.** The task goes last, after the cache breakpoints. A change to the
  shared prefix is a change to both.
- **Nothing is generated without a key press.** Zmist only listens until the
  user asks. Pre-generation is off by default.
- **Audio is never stored.** Only text reaches the database.
- **Every utterance is written to the database as it arrives**, not at the end
  of the call. A crash loses at most the last second.
- **A failed answer never stops the recording.**
- **Unknown ≠ zero.** A failed token count, price lookup or search is an error
  the user sees, never a silent `0` or an empty result.
- **All numbers live in one place.** Model prices in `Pricing.swift`; budgets,
  answer lengths and image sizes in `Budgets.swift`. No magic numbers in code.
- **Every outside service sits behind a protocol**: `SpeechProvider`,
  `AnswerProvider`, `Embedder`. Tests use fakes and never spend money.

## Security guardrails (never violate)

- **API keys and tokens live only in the Keychain.** Never in a file, a log, a
  crash report, a URL or a test fixture.
- **Never commit**: a Developer ID certificate, notarization credentials, the
  Sparkle private key (CI secrets only), a database, a recording, a screenshot
  from a real call, or anyone's course or work files. `.gitignore` covers the
  usual paths; check `git status` before every commit anyway.
- **Jira, Confluence and Figma are read-only.**
- **Logs carry no transcript text and no file contents** — ids, sizes and
  timings only.

## How we build with Claude

1. **Contract first.** No implementation until the contract exists: the
   protocol or type signatures, the data shapes, and the test intent as test
   names or plain sentences. Asked to "do X" with no contract, propose one
   (signatures + test list) and wait for it to be approved or edited.
2. **Three gears for decisions.**
   - *Hard stop* — anything that shapes a contract, the data model, a guardrail
     above, or what the user pays: give 2–3 real options with trade-offs, mark
     one **Recommended** with the why, and wait.
   - *Recommend and proceed* — cheap to reverse: state the choice and the one
     alternative, do it, flag it in the handback.
   - *Just do it* — mechanical, or one sensible answer.
   One decision, one round-trip: a made choice authorizes the work it was about.
3. **Teach the judgment.** When introducing a pattern (actor, AsyncStream,
   protocol boundary, state machine), say in a few sentences what problem it
   solves, when it is overkill, and why it beats the obvious alternative here.
4. **Keep review cheap.** Small diffs, one concern each. Every change comes
   with a handback note: what changed, why, and the 1–2 things Vladyslav must
   verify himself. Flag every assumption.
5. **Plain language, everywhere.** Write for a B2-English reader who does not
   know the codebase. No invented shorthand. Docs lead with what the reader
   must do. Flows and architecture: an ASCII diagram first, then tight prose.
6. **Boy-scout rule, bounded.** Fix what you touch, inside the touched module.
   Never mix a refactor with a behavior change in one commit.
7. **Right altitude.** One responsibility per file; ~200 lines is a smell.
   A type does the job its name names, and only that. Views are thin: layout
   and bindings only. Logic lives in `ZmistCore`, never in a view.
8. **Code reads itself.** Comments: default none. Only for a non-obvious *why*,
   a constraint or a gotcha — never to narrate the next line.
9. **No AI attribution, no staleness traps.** No co-author trailers, no
   "Generated with" footers, no "Claude did X" anywhere. No status sections
   someone must remember to update; derive state from git and the code.

## Swift rules

- Swift 6 language mode with strict concurrency. Shared mutable state lives in
  an `actor`; UI state in `@Observable` types on `@MainActor`.
- Streams of events (audio buffers, transcript tokens, answer tokens) are
  `AsyncStream`s. Every long task is cancellable and checks cancellation.
- No force unwraps and no `try!` outside tests. Errors are typed and carry what
  the user needs to act: what failed and what to do.
- Dependencies are few and pinned: GRDB, sqlite-vec, ZIPFoundation,
  KeyboardShortcuts, Sparkle. A new one is a *hard stop* decision.
- UI strings go through a String Catalog: English base, Ukrainian localization.

## Names

The test: a reader sees only the call line, not the body, and can say what it
does and to what.

- A function is a verb plus its object: `selectPages(for:)`,
  `warmQuickCache()`, not `handle()`, `process()`, `run()`.
- Two to four words. Longer usually means two jobs — split it.
- A type says what it holds or does: `PageSelector`, `CostMeter`. `Manager`,
  `Helper`, `Handler`, `Utils` alone say nothing.
- Terms the spec defines are used exactly: *space*, *conversation*, *material*,
  *page*, *visual page*, *map*, *quick answer*, *detailed answer*
  (1.0 spec §1.4 «Glossary»).

## Testing doctrine

The goal is a suite that **fails if the logic is wrong**, not a green suite.

- Assert outcomes and invariants, not "a fake was called".
- Before writing a test, name the bug it would catch; if you can't, don't
  write it.
- Never weaken a test to make it pass. A red test is a finding.
- Guardrails first: each one above has a test.
- Sample files for every upload scenario live in `Tests/Fixtures/`; a test
  checks that each gets the expected weight and mode.
- The file core is not changed without running the 30-question evaluation
  (1.0 spec §4.8 «Evaluation»): the right page must be among the selected ones
  in at least 95% of cases.

## Findings: real ones only

A finding is a claim about the code. Name the trigger — concrete inputs or
state and the wrong output that follows. No trigger, no finding. Refuted → say
it was wrong and drop it. Still standing → restate the trigger and hold.

## Layout

```
project.yml              XcodeGen spec of the app; the .xcodeproj is generated, not committed
App/                     the macOS app target: SwiftUI views, windows, menu bar
  Resources/             Localizable.xcstrings (English base, Ukrainian)
Packages/ZmistCore/     everything else, as one Swift package, one target
  Sources/
    AudioCapture/        microphone + call audio, two channels
    Transcription/       SpeechProvider, Soniox client
    Transcript/          utterances, rolling summary, history, search
    Spaces/              spaces, conversations, materials
    FileIngestion/       page text, visual pages, descriptions, map, weight
    SearchIndex/         chunks, FTS5, vectors, rank fusion
    Claude/              API client, streaming, cache layers, citations
    Answers/             quick answer, page selection, detailed answer
    ScreenCapture/       screenshots
    Costs/               Pricing, Budgets, CostMeter, daily limit
    Export/              copy, JSON, summary
    Keys/                Keychain, key check
    Hotkeys/             global shortcuts
    Storage/             the database: schema, migrations, records
    Networking/          HTTP transport behind a protocol
    Permissions/         microphone, system audio, screen recording
    Onboarding/          first-launch flow
    Settings/            app settings
    Evaluation/          question set and runner of 1.0 spec §4.8
    WorkTools/           Jira, Confluence, Figma as MCP servers, read-only
  Vendor/CSQLiteVec/     sqlite-vec amalgamation, as released
  Bridges/CObjCException/ catches Objective-C exceptions some AVFoundation calls raise
  Tools/ZmistEval/       `zmist-eval`, the §4.8 evaluation with real keys
  Evaluation/            question format and how to run the evaluation
  Tests/                 Fixtures/ builds every upload scenario in code
docs/specs/              canonical decisions
docs/decisions/          choices made without the owner, for review
```

Modules appear when a roadmap stage needs them, not before.

## Commands

From a clean clone, in the repository root:

```
brew install xcodegen                       # once per Mac
xcodegen generate                           # after a change to project.yml or a new file in App/
swift build  --package-path Packages/ZmistCore
swift test   --package-path Packages/ZmistCore
xcodebuild -scheme Zmist -configuration Debug CODE_SIGNING_ALLOWED=NO build
```

Tests that touch the login Keychain run only when asked:
`ZMIST_KEYCHAIN_TESTS=1 swift test --package-path Packages/ZmistCore`.

## Process & git

- **This is a personal repository.** Commits are authored by Vladyslav's
  personal GitHub account, never the work one. The identity is set in this
  clone's own `.git/config`; before the first commit in a new clone run
  `git config user.email` and stop if it is not the personal address.
- Branch: `short-description` off `main`. Changes reach `main` through a pull
  request.
- Commit messages: imperative, plain English, say what and why. No trailers.
- Only commit or push when asked.
- A PR that changes behavior changes the spec in the same PR.
- A new dependency, a new outside service or a new permission prompt is named
  in the PR text under its own heading.
