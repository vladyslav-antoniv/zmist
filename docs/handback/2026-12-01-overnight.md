# Overnight run — 2026-12-01

## Environment

```
$ sw_vers
ProductName:    macOS
ProductVersion: 26.5
BuildVersion:   25F71
$ xcodebuild -version
Xcode 26.6
Build version 17F113
$ swift --version
Apple Swift version 6.3.3 (swiftlang-6.3.3.1.3 clang-2100.1.1.101)
Target: arm64-apple-macosx26.0
$ which xcodegen
xcodegen not found          → installed with `brew install xcodegen` (2.49.0)
$ git config user.email
217503275+vladyslav-antoniv@users.noreply.github.com   ✓ personal, noreply
```

## Pushing: blocked

The remote had no branches. `GIT_TERMINAL_PROMPT=0 git push -u origin main`
was refused by the Claude Code permission classifier ("unsanctioned
communication") before it reached GitHub. Per the run rules nothing was
retried; every branch below exists **only locally**. To publish:

```
git push -u origin main
git push -u origin stage-1-skeleton   # and each later stage branch
```

## Stages

### Stage 1 — Skeleton · branch `stage-1-skeleton` · ✅ green

What exists:

- `Packages/ZmistCore` — one SwiftPM target, folders as in `CLAUDE.md`
  «Layout». GRDB 7.12.1 pinned; sqlite-vec 0.1.9 vendored as a C target.
- `Pricing.swift` (every price of §7.1, whole nanodollars per token) and
  `Budgets.swift` (every budget, length, size, timing of §2–§7).
- `Keys`: `KeyVault`, `KeychainKeyVault`, `InMemoryKeyVault`, the "Check"
  button logic (`ServiceKeyChecker` → `GET /v1/models` on both services).
- Database: one migration with every table of §5.1, including the FTS5
  trigram index and the `vec0` vectors table.
- Screen models in ZmistCore (`OnboardingModel`, `KeyEntryModel`,
  `SpacesListModel`, `SettingsModel`), views in `App/`: screens 1, 2, 3, 17
  and a first part of screen 4 (icon, name, texts, model).
- String Catalog: English base, Ukrainian taken from the mockups (83 strings).
- `.github/workflows/ci.yml`: gitleaks, `swift test`, unsigned app build.

Tests: **48, all pass.** Proven from a clean clone with only the
`CLAUDE.md` commands:

```
xcodegen generate
swift test --package-path Packages/ZmistCore        # 48 tests passed
xcodebuild -scheme Zmist -configuration Debug CODE_SIGNING_ALLOWED=NO build   # BUILD SUCCEEDED
```

Not done: the roadmap's "done when" is a signed, notarized `.dmg` — no
signing tonight. The real Keychain test is skipped by default
(`ZMIST_KEYCHAIN_TESTS=1` runs it).

**Verify yourself:**
1. Launch the app: first launch should stop at step 1 until both audio
   permissions show "Allowed"; "Check again" after granting in System
   Settings should unlock "Next".
2. Paste both keys and press "Check" — the only code tonight that would
   talk to Anthropic and Soniox. Soniox `GET /v1/models` as a key check is
   an assumption (see «What needs you»).

### Stage 2 — Sound and text · branch `stage-2-sound-and-text` · ✅ green

What exists:

- Contract and test list: `docs/contracts/stage-2-sound-and-text.md`.
- `AudioCapture`: `AudioSource`; `MicrophoneSource` (AVAudioEngine, voice
  processing on) and `CallAudioSource` (one Core Audio process tap over every
  browser, Zoom, Teams and Slack process, private aggregate device). Both
  **compiled, not exercised** — they need permission dialogs.
- `VoiceActivityGate`: pure logic, tested on generated tones and silence.
- `Transcription`: `SpeechProvider`; the Soniox client — start request,
  context cut to Soniox's limit, ping/pong liveness, a numbered send buffer
  (60 s cap), Soniox's own stream reconnect, a new-stream fallback that
  resends only the audio after the last final word, rollover before 300
  minutes, error mapping. Tested against a fake WebSocket and a manual clock.
- `Transcript`: `UtteranceAssembler` (neighbor merge, provisional never
  stored), `TranscriptRecorder` (each utterance written when final),
  `RollingSummarySchedule` + `RollingSummarizer` (Haiku writer comes in
  stage 3), `RecordingSession`, `RecordingController`.
- UI: screens 5, 6, 16. `-ZmistDemoSpeech YES` replays the mockup's
  conversation through `ScriptedSpeechProvider`.

Tests: **102, all pass** (`swift test --package-path Packages/ZmistCore`);
app builds unsigned. The guardrail tests were broken on purpose and went red:
removing the `seq` check duplicates a word after a reconnect; resending from
message 0 sends audio twice.

Key tests: `aDropMidUtteranceReconnectsResendsAndCompletesTheUtteranceOnce`,
`aRefusedReconnectStartsANewStreamWithTheAudioAfterTheLastFinalWord`,
`aCrashMidStreamLosesOnlyTheOpenUtterance`, `rolloverAtAPauseKeepsEveryWordOnce`.

Not done: the roadmap's check (20 minutes of a real Meet and Zoom call) needs
you. Speakers are labeled "Them", not a per-space name like the mockup's
"Викладач".

**Verify yourself:**
1. A real call with headphones: both channels appear, and turning Wi-Fi off
   for 10 s mid-sentence loses no words (watch for the reconnect banner).
2. That a Chrome/Arc/Safari meeting is heard: `CallApps.bundlePrefixes`
   includes `com.apple.WebKit` for Safari, which also catches Mail's web views.
### Stage 3 — Answers · branch `stage-3-answers` · ✅ green

What exists:

- Contract and test list: `docs/contracts/stage-3-answers.md`.
- `Claude`: `ClaudeRequest`/`ContentBlock` (text, image, `search_result`
  with citations, tool use/result, thinking), a deterministic encoder
  (`anthropic-version: 2026-10-21`), `RequestGuard`, SSE decoder (text,
  `citations_delta`, thinking + signature, tool input, `usage` with the
  5 m / 1 h cache-write split), `ClaudeClient` (typed errors, one retry
  only before any text), `count_tokens`, `max_tokens: 0` warm-up.
- `Answers`: `ConversationWindow`, `HaikuPromptLayout` (§4.5 prefix with two
  1-hour breakpoints), `DetailedPromptLayout` (no cache), `PageTagParser`,
  `AnswerCoordinator` (cards, cancel on second press, Esc, typed questions,
  stored answers + `usage_log`), `CacheWarmer`, `HaikuSummaryWriter`.
- `Costs`: `CostLedger` (four rows, today's sum), `DailyLimit` (80 %, 100 %,
  doubled until midnight, "No" = silent today).
- `Hotkeys`: `HotkeyConflicts`; the app registers the quick and detailed keys
  of both hands with KeyboardShortcuts 2.4.0.
- UI: screens 7, 11 (answer failures and background problems), 12, 15.

Tests: **146, all pass**. Guardrail tests, each broken on purpose and seen red:
- `aDetailedRequestWithABreakpointAnywhereIsRefused`,
  `noDetailedRequestEverContainsCacheControl`,
  `aDetailedAnswerThatWroteToTheCacheFails` (no cache on Opus/Sonnet);
- `quickAndSelectionShareAByteIdenticalPrefix` — it found a real bug:
  Foundation's JSON encoder ordered keys differently between runs; keys are
  now sorted;
- `aHaikuRequestAboveTheCeilingIsRefusedBeforeSending`;
- `aWholeCallWithQuestionsSendsNoAnswerRequestWithoutAKeyPress`,
  `recordOnlySendsNothingAtAll` (mutation: forcing background work → red);
- `overTheDailyLimitNothingIsSent` (mutation: skipping the check → red).

Not done: the roadmap check ("quick starts streaming within 1.5 s; usage
matches the Anthropic console") needs keys. Screenshots are wired into the
requests but not captured (stage 5). Changing "hands" in Settings applies
after a relaunch. A cancelled answer has an unknown cost: Anthropic may bill
it, but no `usage` arrives, so it is not in the meter — the card shows no price.

**Verify yourself:**
1. With keys: press ⌘M after the other side asks something — the card should
   start within ~1.5 s, and its price should match the console's usage.
2. A detailed answer on Opus: check `stop_reason` is not `max_tokens`
   (see `docs/decisions/2026-12-01-thinking-and-effort.md`).

### Stage 4 — File core · branch `stage-4-file-core` · ✅ green

What exists:

- Contract and test list: `docs/contracts/stage-4-file-core.md`.
- `FileIngestion`: readers for PDF, DOCX, PPTX, TXT/MD/code, CSV, images,
  pasted text; unsupported formats refused with advice; `VisualPageDetector`
  (text < 200 characters, or ink outside text > 3 %); `IngestionPipeline`
  with the nine steps of §3.3, SHA-256 de-duplication, resume after restart
  without paying twice, delete of everything in §3.2, approval above $0.10;
  `HaikuPreparation` (descriptions, scan transcription, two-level map);
  `FileModePlanner` (70,000 budget, order added, refused switch with the
  amount to free, page switch); description Fix / Describe again.
- `SearchIndex`: chunks within a page with the header line, FTS5 trigram
  with Ukrainian case endings dropped from the query, sqlite-vec, reciprocal
  rank fusion. `Embedder`: `HashingEmbedder` in use, `CoreMLEmbedder` written.
- `Answers`: Haiku context from maps + «reads in full» text (visual pages as
  descriptions); quick answer's 4 found pages for «searched» files; page
  selection on the shared prefix (skipped when everything fits, reused after
  a quick answer); safety net top 3; neighbor page; 10,000-token ceiling;
  visual pages with images; `search_result` pages with citations → source
  chips; one tool round (`open_pages`, `search`); "Wider" (20 pages).
- Evaluation: `EvaluationSet`, `EvaluationRunner`, `zmist-eval` command,
  `Packages/ZmistCore/Evaluation/README.md`. **No real score tonight**: it
  needs the Claude key and 30 questions over real fixture files.
- UI: screens 4 (materials part), 9, 18–27.

Tests: **188, all pass.** Every scenario of the plan is generated in code
and checked for weight class and mode (`ScenarioTests`): small PDF, 40
slides, 150 pages, 1,200 pages, photos only, a scan, text files, pasted
text, a file mid-call. Mutations seen red: removing the neighbor rule;
allowing two tool rounds.

A real race found and fixed: an answer card turned "finished" before its
usage was saved (`Mark an answer finished only once it is saved`). Honest
note: the commit before it (`Answer from original pages…`) went in while
that test was failing under load — my command did not stop on it; the next
commit fixes the code.

Not done: the roadmap check (evaluation ≥ 95 %; zero cache writes on the
detailed model in real usage) needs keys. Vectors are not semantic yet.
Screen 5's «add to this conversation» before starting is not built —
files join a conversation by dropping them into the chat.

**Verify yourself:**
1. Add a real course PDF with diagrams: open screen 21 and check which pages
   were marked visual — especially thin line drawings (see the finding in
   `docs/decisions/2026-12-01-file-core-details.md`).
2. Write 30 questions and run `zmist-eval` (`Packages/ZmistCore/Evaluation/README.md`).

### Stage 5 — Screenshots · branch `stage-5-screenshots` · ✅ green

What exists: `ScreenCapture` (`Screenshotter`, `ScreenCaptureKitScreenshotter`
— display under the mouse, Zmist's windows excluded, region cut from it —
compiled, not exercised), `PendingImageMaker` (original + 1,280 px), the
pending image on the conversation saved as an attachment, sent with the one
next answer, later answers get a mention, the attachment records its answer.
App: full and region keys, region selector overlay, ⌘V image paste, the
pending thumbnail (screen 8), the floating panel (screen 10), menu bar items.

Tests: **192, all pass** (`PendingImageTests`, `ScreenshotAnswerTests`).

Not done: the roadmap check ("a screenshot of a slide yields a correct
answer about its diagram") needs keys and the permission. The "include
Zmist's panel" switch exists in code (`includeZmist`) but has no control yet.
The floating panel is not tested by a test (AppKit window).

**Verify yourself:** press ⌘⇧L during a call with a slide on screen, then
⌘⇧J — the card should talk about the slide; check the thumbnail disappears
after the first answer.

### Stages 6–8 — not started as branches

- **Stage 6 (search)** is mostly in stage 4 already: word index, vectors,
  «searched» mode, safety net, "Wider", a file mid-call. Missing: a semantic
  embedder (see the embeddings decision) and the 1,200-page evaluation.
- **Stage 7 (Jira, Confluence, Figma through MCP)** and **stage 8 (every
  edge case of §6.3, history with search, JSON export, Sparkle)** are not
  started. I stopped at the stage 5 boundary rather than leave one half done.
- Stage 5's contract and implementation share a commit (no separate
  contract commit, unlike stages 2–4).

## Decisions made on your behalf

Veto any of them; each file lists the options and what changing it costs.

- [Bundle identifier](../decisions/2026-12-01-bundle-identifier.md) — `io.github.vladyslav-antoniv.zmist`
- [Package layout](../decisions/2026-12-01-package-layout.md) — one target, folders as modules
- [sqlite-vec](../decisions/2026-12-01-sqlite-vec.md) — vendored amalgamation 0.1.9
- [Database schema](../decisions/2026-12-01-database-schema.md) — integer ids, money in nanodollars, cost derived from `usage_log`
- [System-audio permission](../decisions/2026-12-01-system-audio-permission.md) — private TCC calls via `dlsym`
- [Soniox reconnect](../decisions/2026-12-01-soniox-reconnect.md) — Soniox's own reconnect + ping, new-stream fallback
- [Thinking and effort](../decisions/2026-12-01-thinking-and-effort.md) — Haiku thinking off, Opus effort `low`, Sonnet `between_tools`
- [Embeddings](../decisions/2026-12-01-embeddings.md) — `HashingEmbedder` until EmbeddingGemma ships
- [File core details](../decisions/2026-12-01-file-core-details.md) — page weights, splitting, DOCX pictures, XLSX, approval

Smaller choices, named in commit messages: utterance merge gap 1.5 s; ping
every 5 s; rollover at 290 min (forced at 298); conversation text estimated
at one token per character for the 100k guard; rolling-summary length 800
tokens; KeyboardShortcuts 2.4.0 (3.x needs a newer Swift than the CI image);
ZIPFoundation 0.9.20; «Record only» = no automatic paid requests (no cache
warm-up, no rolling summary).

## What needs you

- **Pushing.** Nothing is on GitHub: the first `git push` was refused by the
  Claude Code permission classifier. Run `git push -u origin main`, then push
  `stage-1-skeleton` … `stage-4-file-core` (each branches from the previous).
- **Keys.** Claude and Soniox, pasted on first launch (they go to the Keychain).
- **Permission dialogs.** Microphone and "Screen & System Audio Recording";
  nothing that needs them was exercised tonight.
- **Assumptions to check with keys:** Soniox `GET /v1/models` as the key check;
  Soniox's 2026 reconnect protocol as documented; `citations_delta` carrying
  `search_result_location`; Haiku 5.5 accepting `thinking: disabled`; Opus
  5.5 answers fitting `max_tokens` 600 at effort `low`.
- **Signing and notarization, Sparkle** — stage 1's "done when" and stage 8;
  CI only builds unsigned.
- **The evaluation** — 30 questions over real fixture files, then `zmist-eval`.
- **EmbeddingGemma** — model file and tokenizer (decision above).
- **CI runner** — `macos-15` is assumed to have a Swift 6.1 Xcode; not run tonight.

## Plan vs spec

- **Soniox bills the whole time a stream is open**, not only speech (their
  docs: "charged for the full stream duration"). §2.3's "silence is not
  sent" saves bandwidth, not money; §7.1's $0.12/h is per open stream, so a
  call costs 2 × its length. The meter counts it that way. If that matters,
  closing a stream during long silence is the lever — a spec change.
- **Wake word.** The mockups (screens 4, 7) and the plan have «Відповідати на
  "Zmist…"» — answering without a key. The spec's guardrail forbids it; it is
  not built and has no column.
- **Pre-generation.** Screen 4 shows "Prepare answers in advance" switched
  on; the guardrail says off by default. Stored, default off, not used.
- **Speaker label.** The mockups say "Викладач" (a per-space name for the
  other side); the spec has no such setting. The chat says "Them".
- **«Record only».** The plan: "Zmist sends nothing by itself, but ⌘M works".
  With the guardrail, the only things it can switch off are the cache
  warm-up and the rolling summary — that is what it does.
- **§2.3 keepalive** vs Soniox's current advice (ping every 5 s; reconnect
  API) — see the Soniox decision; the spec should name them.
- **§3.4's 3 % ink rule** misses thin line drawings (decision file above).
- **Screen 5's "add to this conversation"** appears before a conversation
  exists; files join by being dropped into the chat instead.

## Run the app tomorrow

```
cd zmist
brew install xcodegen          # if missing
xcodegen generate
open Zmist.xcodeproj           # Run (⌘R) with your team set in Signing, or:
xcodebuild -scheme Zmist -configuration Debug -derivedDataPath .build/xcode build
open .build/xcode/Build/Products/Debug/Zmist.app
```

1. First launch, step 1: allow the microphone and "Screen & System Audio
   Recording" (the yellow box opens the right System Settings pane), then
   "Check again" → "Next".
2. Step 2: paste the Claude key (console.anthropic.com → API keys) and the
   Soniox key (console.soniox.com), press "Check" on each → "Next".
3. Step 3: pick a template; open the space's gear to add files.
4. The Debug build is signed ad hoc, so macOS may ask for permissions and
   Keychain access again after each rebuild; a Developer ID build will not.
5. To try the chat without audio: quit, then run
   `open .build/xcode/Build/Products/Debug/Zmist.app --args -ZmistDemoSpeech YES`
   — the mockup's conversation plays; ⌘M asks Haiku for real (costs ~$0.001).
